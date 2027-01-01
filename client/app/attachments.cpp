#include "rules.h"
#include "bridge.h"
#include <commdlg.h>
#include "images.h"
#include <QClipboard>
#include <QMimeData>
#include <QRegularExpression>
#include <QDesktopServices>
#include <QStandardPaths>
#include <QUuid>

void Bridge::attachUrls(QVariantList urls) {
    for(const auto &item:urls){
        if(std::count_if(drafts.cbegin(),drafts.cend(),[this](auto j){return j->server==viewId;})>=5){emit note("Не более пяти вложений");break;}
        auto path=item.toUrl().toLocalFile();
        if(QFileInfo(path).isFile())attach(path);else emit note("Выберите локальный файл");
    }
}

void Bridge::sendFile() {
    auto token=accessToken;
    std::vector<wchar_t> paths(65536);
    OPENFILENAMEW dialog{};dialog.lStructSize=sizeof(dialog);dialog.hwndOwner=GetActiveWindow();
    dialog.lpstrFile=paths.data();dialog.nMaxFile=65536;
    dialog.Flags=OFN_EXPLORER|OFN_NOCHANGEDIR|OFN_FILEMUSTEXIST|OFN_ALLOWMULTISELECT;
    if(!GetOpenFileNameW(&dialog)||token!=accessToken)return;
    auto first=QString::fromWCharArray(paths.data());
    auto ptr=paths.data()+first.size()+1;
    QVariantList list;
    if(!*ptr)list.append(QUrl::fromLocalFile(first));
    while(*ptr){
        auto part=QString::fromWCharArray(ptr);ptr+=part.size()+1;
        list.append(QUrl::fromLocalFile(QDir(first).filePath(part)));
    }
    attachUrls(list);
}

bool Bridge::pasteAttachment() {
    auto mime=QGuiApplication::clipboard()->mimeData();if(!mime)return false;
    QVariantList list;
    for(auto url:mime->urls())if(url.isLocalFile())list.append(url);
    if(!list.isEmpty()){attachUrls(list);return true;}
    if(!mime->hasImage())return false;
    if(std::count_if(drafts.cbegin(),drafts.cend(),[this](auto j){return j->server==viewId;})>=5){emit note("Не более пяти вложений");return true;}
    attach(scratch.filePath("Remote-"+uuid()+".png"),QGuiApplication::clipboard()->image());return true;
}

void Bridge::draftAction(QString id,QString action) {
    for(auto j:std::as_const(drafts))if(j->id==id&&j->server==viewId){
        stopJob(j,true);
        if(action=="remove"){drafts.removeOne(j);stopJob(j,false);changed();}
        else{if(action=="toggle")j->original=!j->original;prepare(j);}
        pump(false);return;
    }
}

void Bridge::batchResult(bool ok) {
    for(auto j:QList<Job>(drafts))if(j->server==viewId){
        if(ok){stopJob(j,false);drafts.removeOne(j);}
        else j->state="error";
    }
    changed();
}

void Bridge::fetchFile(QVariantMap f,QString action) {
    auto id=f["file"].toString();
    if(accessToken.isEmpty()||!QRegularExpression("^[a-f0-9]{32}$").match(id).hasMatch())return;
    for(auto j:std::as_const(downloads))if(j->id==id&&j->server==viewId){
        if(action=="cancel"){
            stopJob(j,false);j->state="cancelled";changed(j);pump(true);return;
        }
        if(j->state=="ready"&&existing(j)){
            if(action=="open")QDesktopServices::openUrl(QUrl::fromLocalFile(j->path));
            if(action=="save"){
                auto path=pick(true,j->name);
                if(!path.isEmpty())preparation.start([this,path,j]{
                    if(!QFile::copy(j->path,path))QMetaObject::invokeMethod(this,[this]{emit note("Выберите свободное имя");});
                });
            }
            return;
        }
        if((action=="auto"&&j->state!="ready")||action=="check"||j->state=="queued"||j->state=="active")return;
        downloads.removeOne(j);break;
    }
    auto j=std::make_shared<Transfer>();j->server=viewId;j->id=id;j->down=true;j->kind=f["kind"].toString();
    j->name=cleanName(f["filename"].toString());j->size=f["size"].toLongLong();
    auto digest=f["digest"].toString();
    if(QRegularExpression("^[a-f0-9]{64}$").match(digest).hasMatch())j->digest=digest;
    downloads.append(j);
    if(existing(j))downloaded(j);
    else if(action=="check")downloads.removeOne(j);
    else{changed(j);pump(true);}
}

void Bridge::openDownloads() {QDir().mkpath(destination());QDesktopServices::openUrl(QUrl::fromLocalFile(destination()));}

QString Bridge::uuid() {return QUuid::createUuid().toString(QUuid::Id128);}

QString Bridge::destination() {return QStandardPaths::writableLocation(QStandardPaths::DownloadLocation)+"/Remote Downloads";}

QNetworkRequest Bridge::request(QString id,QString server) {
    QNetworkRequest r(QUrl("https://"+loginAddress+"/web/files/"+id));
    r.setPeerVerifyName(host);
    r.setRawHeader("X-Remote-Server",server.toUtf8());
    r.setRawHeader("Host",host.toUtf8());
    r.setRawHeader("Authorization","Bearer "+accessToken.toUtf8());
    r.setAttribute(QNetworkRequest::RedirectPolicyAttribute,QNetworkRequest::ManualRedirectPolicy);
    r.setTransferTimeout(60000);
    return r;
}

void Bridge::changed(Job j) {
    if(j&&j->down){emit downloadChanged(j->id,j->data());return;}
    QVariantList items;
    for(auto f:drafts)if(f->server==viewId)items.append(f->data());
    emit draftsChanged(items);
}

void Bridge::fail(Job j,QString e) {
    j->state="error";j->error=e;j->sink.reset();
    changed(j);if(!j->down)emit note(e);
}

void Bridge::stopJob(Job j,bool discard) {
    auto r=j->reply.data();j->reply=nullptr;
    if(r)r->abort();
    j->sink.reset();
    if(!j->down&&scratch.isValid()){
        QFile::remove(scratch.filePath(j->key+".jpg"));
        if(!discard&&QFileInfo(j->path).absolutePath()==scratch.path())QFile::remove(j->path);
    }
    if(discard&&!j->down&&!j->key.isEmpty()&&!accessToken.isEmpty())
        net.deleteResource(request(j->key,j->server));
}

void Bridge::resetTransfers() {
    for(auto j:drafts)stopJob(j,false);
    for(auto j:downloads)stopJob(j,false);
    drafts.clear();downloads.clear();accessToken.clear();changed();
}

QString Bridge::cleanName(QString name) {
    name=QFileInfo(name).fileName().replace(QRegularExpression(R"([<>:"/\\|?*\x00-\x1f])"),"_");
    name.remove(QRegularExpression("[ .]+$"));
    if(name.isEmpty()||QRegularExpression("^(con|prn|aux|nul|com[0-9]|lpt[0-9])(\\.|$)",QRegularExpression::CaseInsensitiveOption).match(name).hasMatch())name.prepend("_");
    return name;
}

QString Bridge::indexKey(Job j) {return "downloads/"+(j->digest.isEmpty()?QString((cacheScope+"/"+j->id).toUtf8().toHex()):j->digest);}

bool Bridge::existing(Job j) {
    auto key=indexKey(j);
    auto path=settings.value(key).toString();
    QFileInfo info(path);
    if(path.isEmpty()||info.absolutePath()!=destination()||!info.isFile()||info.size()!=j->size||
       info.lastModified().toMSecsSinceEpoch()!=settings.value(key+"/time").toLongLong())return false;
    j->path=path;return true;
}

void Bridge::downloaded(Job j) {
    j->state="ready";j->done=j->size;
    changed(j);
    if(j->kind=="video")posters.add(j->id,QUrl::fromLocalFile(j->path));
}

void Bridge::drain(Job j) {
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

void Bridge::finishDownload(Job j) {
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

void Bridge::pauseTransfers(){
    for(const auto &job:drafts+downloads){
        if(job->state!="active"&&(job->down||(job->state!="ready"&&job->state!="error")))continue;
        auto reply=job->reply.data();job->reply=nullptr;
        if(reply){reply->disconnect(this);reply->abort();reply->deleteLater();}
        job->sink.reset();job->hash.reset();job->done=0;job->state="queued";
        changed(job);
    }
}

void Bridge::pump(bool down) {
    if(restoring||accessToken.isEmpty())return;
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
            j->reply=net.get(request(j->id,j->server));
            j->reply->setReadBufferSize(262144);
            connect(j->reply,&QIODevice::readyRead,this,[this,j]{drain(j);});
        }else{
            bool photo=j->kind=="image"&&!j->original;
            auto src=new QFile(photo?scratch.filePath(j->key+".jpg"):j->path);
            if(!src->open(QIODevice::ReadOnly)||src->size()<1||src->size()>fileLimit){
                delete src;fail(j,"Нужен непустой файл до "+QString::number(fileLimit>>20)+" МБ");continue;
            }
            j->size=src->size();
            auto req=request(j->key,j->server);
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

void Bridge::prepare(Job j,QImage clipboard) {
    j->key=uuid();j->state="preparing";j->done=0;j->error.clear();changed(j);
    if(j->kind!="image"||j->original){j->state="queued";changed(j);pump(false);return;}
    const QString path=j->path,key=j->key,target=scratch.filePath(key+".jpg");
    preparation.start([this,j,path,key,target,clipboard]{
        bool success=clipboard.isNull()||clipboard.save(path,"PNG");
        QImageReader reader(path);reader.setAutoTransform(true);
        auto size=reader.size();
        if(size.isValid()&&size.width()*qint64(size.height())<=60000000&&success){
            success=Images::read(reader).save(target,"JPEG",85);
        }else success=false;
        QMetaObject::invokeMethod(this,[this,j,key,success]{
            if(!drafts.contains(j)||j->key!=key){QFile::remove(scratch.filePath(key+".jpg"));return;}
            if(!success){fail(j,"Не удалось сжать фото. Выберите оригинал");return;}
            j->state="queued";changed(j);pump(false);
        },Qt::QueuedConnection);
    });
}

void Bridge::attach(QString path,QImage img) {
    if(accessToken.isEmpty()||!scratch.isValid())return;
    auto j=std::make_shared<Transfer>();j->server=viewId;j->id=uuid();j->path=path;j->name=QFileInfo(path).fileName();
    j->kind=ClientRules::attachmentKind(path);
    drafts.append(j);
    if(j->kind=="video")posters.add(j->id,QUrl::fromLocalFile(path));
    prepare(j,img);
}

QVariantList Bridge::messageFiles(QVariantMap message) {
    const auto files = ClientRules::attachments(message);
    for (const auto &item : files) {
        const auto file = item.toMap();
        if (file.value("removed").toBool()) continue;
        const auto kind = file.value("kind").toString();
        fetchFile(file, kind=="image" || kind=="video" || kind=="audio" ? "auto" : "check");
    }
    return files;
}
