    QString cacheScope,fileToken;
    QTimer keyPoll;
    Posters posters{[this](QString id,QString jpg){emit posterReady(id,jpg);}};
    QNetworkAccessManager net;
    QTemporaryDir scratch;
    QThreadPool preparation;
    struct Transfer {
        QString id,key,path,name,kind,state="queued",error,digest;
        bool original=false,down=false;
        qint64 size=0,done=0;
        QPointer<QNetworkReply> reply;
        std::unique_ptr<QTemporaryFile> sink;
        QElapsedTimer lastUpdate;
        QCryptographicHash hash{QCryptographicHash::Sha256};
        QVariantMap data()const{
            return {{"id",id},{"key",key},{"name",name},{"kind",kind},{"state",state},{"error",error},
                {"original",original},{"size",size},{"done",done},{"url",!path.isEmpty()&&(!down||state=="ready")?QUrl::fromLocalFile(path).toString():QString()}};
        }
    };
    using Job=std::shared_ptr<Transfer>;
    QList<Job> drafts,downloads;
    qint64 fileLimit=100LL<<20;
    static QString uuid(){return QUuid::createUuid().toString(QUuid::Id128);}
    static QString destination(){return QStandardPaths::writableLocation(QStandardPaths::DownloadLocation)+"/Remote Downloads";}
    QNetworkRequest request(QString id){
        QNetworkRequest r(QUrl("https://"+loginAddress+"/web/files/"+id));
        r.setPeerVerifyName(host);
        r.setRawHeader("Host",host.toUtf8());
        r.setRawHeader("Authorization","Bearer "+fileToken.toUtf8());
        r.setAttribute(QNetworkRequest::RedirectPolicyAttribute,QNetworkRequest::ManualRedirectPolicy);
        r.setTransferTimeout(60000);
        return r;
    }
    void changed(Job j={}){
        if(j&&j->down){emit downloadChanged(j->id,j->data());return;}
        QVariantList items;
        for(auto f:drafts)items.append(f->data());
        emit draftsChanged(items);
    }
    void fail(Job j,QString e){
        j->state="error";j->error=e;j->sink.reset();
        changed(j);if(!j->down)emit note(e);
    }
    void stopJob(Job j,bool discard){
        auto r=j->reply.data();j->reply=nullptr;
        if(r)r->abort();
        j->sink.reset();
        if(!j->down&&scratch.isValid()){
            QFile::remove(scratch.filePath(j->key+".jpg"));
            if(!discard&&QFileInfo(j->path).absolutePath()==scratch.path())QFile::remove(j->path);
        }
        if(discard&&!j->down&&!j->key.isEmpty()&&!fileToken.isEmpty())
            net.deleteResource(request(j->key));
    }
    void resetTransfers(){
        for(auto j:drafts)stopJob(j,false);
        for(auto j:downloads)stopJob(j,false);
        drafts.clear();downloads.clear();fileToken.clear();changed();
    }
    static QString cleanName(QString name){
        name=QFileInfo(name).fileName().replace(QRegularExpression(R"([<>:"/\\|?*\x00-\x1f])"),"_");
        name.remove(QRegularExpression("[ .]+$"));
        if(name.isEmpty()||QRegularExpression("^(con|prn|aux|nul|com[0-9]|lpt[0-9])(\\.|$)",QRegularExpression::CaseInsensitiveOption).match(name).hasMatch())name.prepend("_");
        return name;
    }
    QString indexKey(Job j){return "downloads/"+(j->digest.isEmpty()?QString((cacheScope+"/"+j->id).toUtf8().toHex()):j->digest);}
    bool existing(Job j){
        auto key=indexKey(j);
        auto path=settings.value(key).toString();
        QFileInfo info(path);
        if(path.isEmpty()||info.absolutePath()!=destination()||!info.isFile()||info.size()!=j->size||
           info.lastModified().toMSecsSinceEpoch()!=settings.value(key+"/time").toLongLong())return false;
        j->path=path;return true;
    }
    void downloaded(Job j){
        j->state="ready";j->done=j->size;
        changed(j);
        if(j->kind=="video")posters.add(j->id,QUrl::fromLocalFile(j->path));
    }
    void drain(Job j){
        auto r=j->reply.data();
        if(!r||r->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt()!=200)return;
        while(r->bytesAvailable()){
            auto block=r->read(65536);
            if(block.isEmpty()||j->done+block.size()>j->size||j->sink->write(block)!=block.size()){
                r->abort();return;
            }
            j->done+=block.size();j->hash.addData(block);
        }
        if(!j->lastUpdate.isValid()||j->lastUpdate.elapsed()>90){j->lastUpdate.start();changed(j);}
    }
    void finishDownload(Job j){
        if(j->size!=j->done||!j->sink->flush()||(!j->digest.isEmpty()&&j->hash.result().toHex()!=j->digest.toLatin1())){
            fail(j,"Файл повреждён");return;
        }
        j->sink->close();
        QFileInfo f(j->name);
        for(int i=0;;i++){
            QString name=i?f.completeBaseName()+" ("+QString::number(i)+")"+(f.suffix().isEmpty()?"":"."+f.suffix()):j->name;
            j->path=destination()+"/"+name;
            if(QFile::exists(j->path))continue;
            if(!j->sink->rename(j->path)){fail(j,"Ошибка сохранения");return;}
            break;
        }
        j->sink->setAutoRemove(false);j->sink.reset();
        settings.setValue(indexKey(j),j->path);
        settings.setValue(indexKey(j)+"/time",QFileInfo(j->path).lastModified().toMSecsSinceEpoch());
        downloaded(j);
    }
    void pump(bool down){
        auto jobs=down?downloads:drafts;
        int available=2;
        for(auto j:jobs)if(j->state=="active")--available;
        for(auto j:jobs){
            if(!available||j->state!="queued")continue;
            j->state="active";
            if(down){
                if(existing(j)){downloaded(j);continue;}
                bool duplicate=false;
                for(auto other:jobs)if(other!=j&&other->state=="active"&&indexKey(j)==indexKey(other))duplicate=true;
                if(duplicate){j->state="queued";continue;}
                QDir().mkpath(destination());
                j->sink=std::make_unique<QTemporaryFile>(destination()+"/.remote-XXXXXX.part");
                if(!j->sink->open()){fail(j,"Нет доступа к папке");continue;}
                j->reply=net.get(request(j->id));
                j->reply->setReadBufferSize(262144);
                connect(j->reply,&QIODevice::readyRead,this,[this,j]{drain(j);});
            }else{
                bool photo=j->kind=="image"&&!j->original;
                auto src=new QFile(photo?scratch.filePath(j->key+".jpg"):j->path);
                if(!src->open(QIODevice::ReadOnly)||src->size()<1||src->size()>fileLimit){
                    delete src;fail(j,"Нужен непустой файл до "+QString::number(fileLimit>>20)+" МБ");continue;
                }
                j->size=src->size();
                auto req=request(j->key);
                req.setHeader(QNetworkRequest::ContentLengthHeader,j->size);
                req.setHeader(QNetworkRequest::ContentTypeHeader,"application/octet-stream");
                req.setAttribute(QNetworkRequest::DoNotBufferUploadDataAttribute,true);
                req.setRawHeader("X-File-Name",QUrl::toPercentEncoding(photo?QFileInfo(j->name).completeBaseName()+".jpg":j->name));
                req.setRawHeader("X-File-Kind",j->original?QByteArray("file"):j->kind.toUtf8());
                j->reply=net.put(req,src);src->setParent(j->reply);
                connect(j->reply,&QNetworkReply::uploadProgress,this,[this,j](qint64 n,qint64){if(j->reply){j->done=n;changed(j);}});
            }
            --available;
            auto r=j->reply.data();
            connect(r,&QNetworkReply::finished,this,[this,j,r]{
                r->deleteLater();
                if(j->reply!=r)return;
                if(j->down)drain(j);
                j->reply=nullptr;
                auto code=r->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
                if(r->error()||code!=(j->down?200:201)){
                    if(j->down&&code==404){j->sink.reset();j->state="removed";changed(j);}
                    else fail(j,code==413?"Превышен размер файла или квота":"Ошибка передачи");
                }else if(j->down)finishDownload(j);
                else{j->state="ready";changed(j);}
                pump(j->down);
            });
            changed(j);
        }
    }
    void prepare(Job j,QImage clipboard={}){
        j->key=uuid();j->state="preparing";j->done=0;j->error.clear();changed(j);
        if(j->kind!="image"||j->original){j->state="queued";changed(j);pump(false);return;}
        const QString path=j->path,key=j->key,target=scratch.filePath(key+".jpg");
        preparation.start([this,j,path,key,target,clipboard]{
            bool success=clipboard.isNull()||clipboard.save(path,"PNG");
            QImageReader reader(path);reader.setAutoTransform(true);
            auto size=reader.size();
            if(size.isValid()&&size.width()*qint64(size.height())<=60000000&&success){
                if(size.width()>2560||size.height()>2560)reader.setScaledSize(size.scaled(2560,2560,Qt::KeepAspectRatio));
                success=reader.read().save(target,"JPEG",85);
            }else success=false;
            QMetaObject::invokeMethod(this,[this,j,key,success]{
                if(!drafts.contains(j)||j->key!=key){QFile::remove(scratch.filePath(key+".jpg"));return;}
                if(!success){fail(j,"Не удалось сжать фото. Выберите оригинал");return;}
                j->state="queued";changed(j);pump(false);
            },Qt::QueuedConnection);
        });
    }
    void attach(QString path,QImage img={}){
        if(fileToken.isEmpty()||!scratch.isValid())return;
        auto j=std::make_shared<Transfer>();j->id=uuid();j->path=path;j->name=QFileInfo(path).fileName();
        auto ext=QFileInfo(path).suffix().toLower();
        j->kind="file";
        if(QStringList{"jpeg","jpg","png","bmp","webp","gif"}.contains(ext))j->kind="image";
        if(QStringList{"mp4","mov","mkv","webm","avi","m4v"}.contains(ext))j->kind="video";
        if(QStringList{"mp3","ogg","wav","aac","flac","m4a","opus"}.contains(ext))j->kind="audio";
        drafts.append(j);
        if(j->kind=="video")posters.add(j->id,QUrl::fromLocalFile(path));
        prepare(j,img);
    }
