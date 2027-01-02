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
        if(std::count_if(transfers.drafts.cbegin(),transfers.drafts.cend(),[this](auto j){return j->server==viewId;})>=5){emit note("Не более пяти вложений");break;}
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
    if(std::count_if(transfers.drafts.cbegin(),transfers.drafts.cend(),[this](auto j){return j->server==viewId;})>=5){emit note("Не более пяти вложений");return true;}
    QDir().mkpath(queueFolder());attach(queueFolder()+"/Remote-"+uuid()+".png",QGuiApplication::clipboard()->image());return true;
}

void Bridge::draftAction(QString id,QString action) {
    for(auto j:QList<Job>(transfers.drafts))if(j->id==id&&j->server==viewId){
        if(action=="pause"){pauseJob(j);pump(false);return;}
        if(action=="resume"||action=="retry"){j->retries=0;prepare(j,{},true);return;}
        stopJob(j,true);
        if(action=="remove"){transfers.drafts.removeOne(j);stopJob(j,false);changed();}
        else{if(action=="toggle")j->original=!j->original;prepare(j);}
        pump(false);return;
    }
}

void Bridge::batchResult(bool ok) {
    for(auto j:QList<Job>(transfers.drafts))if(j->server==viewId){
        if(ok){stopJob(j,false);transfers.drafts.removeOne(j);}
        else j->state="error";
    }
    changed();
}

Bridge::Job Bridge::downloadJob(const QVariantMap &file) {
    auto j=std::make_shared<Transfer>();
    j->server=viewId;j->id=file.value("file").toString();j->down=true;
    j->kind=file.value("kind").toString();
    j->name=cleanName(file.value("filename").toString());j->size=file.value("size").toLongLong();
    const auto digest=file.value("digest").toString();
    static const QRegularExpression validDigest("^[a-f0-9]{64}$");
    if(validDigest.match(digest).hasMatch())j->digest=digest;
    return j;
}

QVariantMap Bridge::downloadStatus(QVariantMap file) {
    const auto id=file.value("file").toString();
    if(id.isEmpty()||accessToken.isEmpty())return {};
    for(const auto &job:std::as_const(transfers.downloads))
        if(job->server==viewId&&job->id==id)return job->data();
    if(auto item=transfers.recent.object(viewId+"/"+id))return *item;
    auto j=downloadJob(file);
    if(!existing(j))return {};
    j->state="ready";j->done=j->size;
    return j->data();
}

void Bridge::fetchFile(QVariantMap f,QString action) {
    auto id=f["file"].toString();
    static const QRegularExpression validId("^[a-f0-9]{32}$");
    if(accessToken.isEmpty()||!validId.match(id).hasMatch())return;
    for(auto j:QList<Job>(transfers.downloads))if(j->id==id&&j->server==viewId){
        if(action=="pause"){pauseJob(j);pump(true);return;}
        if(action=="cancel"){
            stopJob(j,false);
            if(!j->partial.isEmpty())disk.start([path=j->partial]{QFile::remove(path);});
            j->state="cancelled";changed(j);pump(true);return;
        }
        if(action=="auto"||action=="check"||j->state=="queued"||j->state=="active")return;
        transfers.downloads.removeOne(j);break;
    }
    if(action=="pause"||action=="cancel")return;
    auto j=downloadJob(f);
    const auto key=viewId+"/"+id;
    const auto recent=transfers.recent.object(key);
    if(action=="auto"&&recent&&recent->value("state")!="ready")return;
    transfers.recent.remove(key);
    if(existing(j)){
        downloaded(j);
        if(action=="open")QDesktopServices::openUrl(QUrl::fromLocalFile(j->path));
        if(action=="save"){
            auto path=pick(true,j->name);
            if(!path.isEmpty())preparation.start([this,path,j]{
                if(!QFile::copy(j->path,path))QMetaObject::invokeMethod(this,[this]{emit note("Выберите свободное имя");});
            });
        }
    }else if(action!="check"){
        transfers.downloads.append(j);changed(j);pump(true);
    }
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

void Bridge::changed(Job j,bool persist) {
    const bool terminal=j&&j->down&&(j->state=="ready"||j->state=="removed"||j->state=="cancelled");
    if(terminal)transfers.complete(j);
    if(persist||terminal)saveQueue();
    if(j&&j->down){
        if(j->server==viewId)emit downloadChanged(j->id,j->data());
        return;
    }
    QVariantList items;
    for(auto f:transfers.drafts)if(f->server==viewId)items.append(f->data());
    emit draftsChanged(items);
}

void Bridge::fail(Job j,QString e) {
    j->state="error";j->error=e;j->cancelWork();
    changed(j);if(!j->down)emit note(e);
}

void Bridge::stopJob(Job j,bool discard) {
    auto r=j->reply.data();j->reply=nullptr;
    if(r)r->abort();
    j->cancelWork();
    if(!j->down&&scratch.isValid()){
        QFile::remove(scratch.filePath(j->key+".jpg"));
        if(!discard&&(QFileInfo(j->path).absolutePath()==scratch.path()||(!cacheScope.isEmpty()&&QFileInfo(j->path).absolutePath()==queueFolder())))QFile::remove(j->path);
    }
    if(discard&&!j->down&&!j->key.isEmpty()&&!accessToken.isEmpty())
        net.deleteResource(request(j->key,j->server));
}

void Bridge::resetTransfers() {
    for(auto j:transfers.drafts)stopJob(j,false);
    for(auto j:transfers.downloads)stopJob(j,false);
    transfers.clear();accessToken.clear();lastQueue.clear();changed();
}

QString Bridge::cleanName(QString name) {
    name=QFileInfo(name).fileName().replace(QRegularExpression(R"([<>:"/\\|?*\x00-\x1f])"),"_");
    name.remove(QRegularExpression("[ .]+$"));
    if(name.isEmpty()||QRegularExpression("^(con|prn|aux|nul|com[0-9]|lpt[0-9])(\\.|$)",QRegularExpression::CaseInsensitiveOption).match(name).hasMatch())name.prepend("_");
    return name;
}

QString Bridge::indexKey(Job j) {return "downloads/"+QString::fromLatin1(QCryptographicHash::hash((cacheScope+"/"+j->server+"/"+j->id+"/"+j->digest).toUtf8(),QCryptographicHash::Sha256).toHex());}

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
    if(!r||r->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt()!=206)return;
    const auto remaining=qMin<qint64>(2097152,j->size-j->done)-j->block.size();
    if(r->bytesAvailable()>remaining){r->abort();return;}
    j->block+=r->readAll();
}

// A single disk worker serializes appends, cancellation and rehashing a partial file.
// Results from an older pause/retry generation must not advance the current job.
void Bridge::processPart(Job j,bool resume) {
    auto block=std::exchange(j->block,{});
    const auto path=j->partial;
    const auto offset=j->done,total=j->size;
    const auto generation=++j->generation;
    auto hash=resume?std::make_shared<QCryptographicHash>(QCryptographicHash::Sha256):j->hash;
    disk.start([this,j,path,offset,total,generation,block=std::move(block),hash,resume]{
        QFile file(path);
        bool ok=file.open(QIODevice::ReadWrite);
        auto count=file.size();
        if(resume){
            ok=ok&&count>=0&&count<=total&&hash->addData(&file);
        }else{
            ok=ok&&!block.isEmpty()&&count==offset&&file.seek(offset)&&
                file.write(block)==block.size()&&file.flush();
            if(ok){hash->addData(block);count+=block.size();}
        }
        file.close();
        QMetaObject::invokeMethod(this,[this,j,ok,count,generation,hash]{
            if(j->generation!=generation||!transfers.downloads.contains(j))return;
            if(!ok){fail(j,"Ошибка чтения или записи файла");}
            else{
                j->hash=hash;j->done=count;
                if(count==j->size)finishDownload(j);
                else{j->state="queued";if(j->server==viewId)emit downloadChanged(j->id,j->data());}
            }
            pump(true);
        },Qt::QueuedConnection);
    });
}

void Bridge::finishDownload(Job j) {
    if(j->size!=j->done||(!j->digest.isEmpty()&&j->hash->result().toHex()!=j->digest.toLatin1())){
        QFile::remove(j->partial);fail(j,"Файл повреждён");return;
    }
    QFileInfo f(j->name);
    for(int i=0;;i++){
        QString name=i?f.completeBaseName()+" ("+QString::number(i)+")"+(f.suffix().isEmpty()?"":"."+f.suffix()):j->name;
        j->path=destination()+"/"+name;
        if(QFile::exists(j->path))continue;
        if(!QFile::rename(j->partial,j->path)){fail(j,"Ошибка сохранения");return;}
        break;
    }
    j->cancelWork();
    settings.setValue(indexKey(j),j->path);
    settings.setValue(indexKey(j)+"/time",QFileInfo(j->path).lastModified().toMSecsSinceEpoch());
    downloaded(j);
}

void Bridge::pauseTransfers(){
    for(const auto &job:transfers.drafts+transfers.downloads){
        if(job->state!="waiting"&&job->state!="active"&&(job->down||(job->state!="ready"&&job->state!="error")))continue;
        auto reply=job->reply.data();job->reply=nullptr;
        if(reply){reply->disconnect(this);reply->abort();reply->deleteLater();}
        job->cancelWork();job->done=0;job->probe=true;job->state="queued";
        changed(job);
    }
}

QString Bridge::queueKey() const {
    return "queue/"+QString::fromLatin1(QCryptographicHash::hash(cacheScope.toUtf8(),QCryptographicHash::Sha256).toHex());
}

QString Bridge::queueFolder() const {
    return QFileInfo(accounts.fileName()).absolutePath()+"/"+queueKey();
}

void Bridge::saveQueue(){
    if(cacheScope.isEmpty()||loadingQueue)return;
    const auto key=queueKey();
    QJsonArray rows;
    for(const auto &j:transfers.drafts+transfers.downloads){
        if(j->down&&(j->state=="ready"||j->state=="removed"||j->state=="cancelled"))continue;
        rows.append(QJsonObject{{"server",j->server},{"name",j->name},{"id",j->id},{"key",j->key},
            {"path",j->down?QString():j->path},{"original",j->original},{"kind",j->kind},{"digest",j->digest},
            {"size",j->size},{"down",j->down},{"paused",j->state=="paused"},{"stamp",j->stamp}});
    }
    const auto json=QJsonDocument(rows).toJson(QJsonDocument::Compact);
    if(json==lastQueue)return;
    if(rows.isEmpty())accounts.remove(key);
    else{
        const auto sealed=protect(json,key,true);
        if(sealed.isEmpty())return;
        accounts.setValue(key,sealed);
    }
    lastQueue=json;accounts.sync();
}

void Bridge::restoreQueue(){
    loadingQueue=true;
    const auto key=queueKey();
    const auto rows=QJsonDocument::fromJson(protect(accounts.value(key).toByteArray(),key,false)).array();
    QDir().mkpath(queueFolder());
    const auto cutoff=QDateTime::currentDateTimeUtc().addDays(-7);
    for(const auto &entry:QDir(queueFolder()).entryInfoList({"*.part"},QDir::Files|QDir::NoSymLinks)){
        if(entry.lastModified()<cutoff)QFile::remove(entry.absoluteFilePath());
    }
    for(const auto &v:rows){
        auto o=v.toObject();
        auto j=std::make_shared<Transfer>();
        j->server=o["server"].toString();j->name=cleanName(o["name"].toString());j->id=o["id"].toString();
        j->key=o["key"].toString();j->path=o["path"].toString();j->kind=o["kind"].toString();
        j->original=o["original"].toBool();j->down=o["down"].toBool();j->digest=o["digest"].toString();
        j->size=o["size"].toInteger();j->stamp=o["stamp"].toInteger();
        if(!QRegularExpression("^[a-f0-9]{32}$").match(j->id).hasMatch())continue;
        j->state=o["paused"].toBool()?"paused":"queued";
        if(j->down){
            j->partial=queueFolder()+"/"+j->id+".part";
            j->done=QFileInfo(j->partial).size();
            transfers.downloads.append(j);changed(j);
        }else{
            transfers.drafts.append(j);
            const QFileInfo f(j->path);
            if(!f.isFile()||(j->stamp&&f.lastModified().toMSecsSinceEpoch()!=j->stamp)){
                fail(j,"Файл изменён или отсутствует. Прикрепите его заново");continue;
            }
            if(j->state!="paused")prepare(j,{},true);
        }
    }
    loadingQueue=false;changed();
}

void Bridge::pauseJob(Job j){
    if(auto r=j->reply.data()){j->reply=nullptr;r->disconnect(this);r->abort();r->deleteLater();}
    j->cancelWork();j->probe=true;
    j->state="paused";changed(j);
}
void Bridge::pump(bool down) {
    if(restoring||loadingQueue||accessToken.isEmpty())return;
    const auto jobs=down?transfers.downloads:transfers.drafts;
    int available=2;
    for(auto j:jobs)if(j->state=="active")--available;
    for(auto j:jobs){
        if(available<=0||j->state!="queued")continue;
        j->state="active";
        if(down){
            if(existing(j)){downloaded(j);continue;}
            bool duplicate=false;
            for(auto other:jobs)if(other!=j&&other->state=="active"&&indexKey(j)==indexKey(other))duplicate=true;
            if(duplicate){j->state="queued";continue;}
            QDir().mkpath(destination());QDir().mkpath(queueFolder());
            if(!j->hash){
                j->partial=queueFolder()+"/"+j->id+".part";
                --available;
                processPart(j,true);
                continue;
            }
            auto req=request(j->id,j->server);
            req.setRawHeader("Range","bytes="+QByteArray::number(j->done)+"-"+QByteArray::number(qMin(j->done+2097151,j->size-1)));
            j->reply=net.get(req);
            j->reply->setReadBufferSize(262144);
            connect(j->reply,&QIODevice::readyRead,this,[this,j]{drain(j);});
        }else{
            bool photo=j->kind=="image"&&!j->original;
            QFile src(photo?scratch.filePath(j->key+".jpg"):j->path);
            if(!src.open(QIODevice::ReadOnly)||src.size()!=j->size||!transfers.accepts(j)||!src.seek(j->done)){
                fail(j,"Проверьте файл и ограничение размера");continue;
            }
            auto req=request(j->key,j->server);
            req.setHeader(QNetworkRequest::ContentTypeHeader,"application/octet-stream");
            req.setRawHeader("X-File-Name",QUrl::toPercentEncoding(photo?QFileInfo(j->name).completeBaseName()+".jpg":j->name));
            req.setRawHeader("X-File-Kind",j->original?QByteArray("file"):j->kind.toUtf8());
            req.setRawHeader("X-Upload-Length",QByteArray::number(j->size));
            req.setRawHeader("X-Upload-Offset",QByteArray::number(j->done));
            req.setRawHeader("X-Upload-Digest",j->digest.toLatin1());
            const auto part=j->probe?QByteArray():src.read(2097152);
            if(!j->probe&&part.isEmpty()){fail(j,"Ошибка чтения");continue;}
            j->reply=net.put(req,part);
        }
        --available;
        auto r=j->reply.data();
        connect(r,&QNetworkReply::finished,this,[this,j,r]{
            r->deleteLater();
            if(j->reply!=r)return;
            if(j->down)drain(j);
            j->reply=nullptr;
            const auto code=r->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            if(r->error()||(code!=(j->down?206:201)&&!(code==204&&!j->down))){
                j->probe=true;
                if(j->down&&(code==404||code==403)){j->cancelWork();QFile::remove(j->partial);j->state="removed";changed(j);}
                else if((!code||code==409||code==401||code>=500)&&j->retries++<4){
                    j->cancelWork();j->state="waiting";changed(j);
                    QTimer::singleShot(1500*j->retries,this,[this,j]{
                        if(j->state=="waiting"&&(j->down?transfers.downloads:transfers.drafts).contains(j)){j->state="queued";pump(j->down);}
                    });
                }else fail(j,code==413?"Превышен размер файла или квота":code==422?"Файл изменился":"Ошибка передачи");
            }else if(j->down){
                j->retries=0;
                processPart(j,false);
                return;
            }else{
                bool ok=false;
                const auto n=r->rawHeader("X-Upload-Offset").toLongLong(&ok);
                if(!ok||n<0||n>j->size||(code==201)!=(n==j->size)||(!j->probe&&n==j->done))fail(j,"Ошибка позиции передачи");
                else{j->retries=0;j->done=n;j->probe=false;j->state=code==201?"ready":"queued";changed(j,false);}
            }
            pump(j->down);
        });
        changed(j,false);
    }
}

void Bridge::prepare(Job j,QImage clipboard,bool resume) {
    if(!resume||j->key.isEmpty())j->key=uuid();
    j->state="preparing";j->done=0;j->probe=resume;j->error.clear();
    if(!clipboard.isNull()&&!clipboard.save(j->path,"PNG")){fail(j,"Не удалось сохранить снимок");return;}
    j->stamp=QFileInfo(j->path).lastModified().toMSecsSinceEpoch();
    changed(j);
    const bool photo=j->kind=="image"&&!j->original;
    const QString path=j->path,key=j->key,target=scratch.filePath(key+".jpg");
    preparation.start([this,j,path,key,target,photo]{
        bool ok=true;
        if(photo){
            QImageReader reader(path);reader.setAutoTransform(true);
            auto size=reader.size();
            ok=size.isValid()&&size.width()*qint64(size.height())<=60000000&&Images::read(reader).save(target,"JPEG",85);
        }
        QFile file(photo?target:path);
        QCryptographicHash hash(QCryptographicHash::Sha256);
        ok=ok&&file.open(QIODevice::ReadOnly)&&hash.addData(&file);
        QMetaObject::invokeMethod(this,[this,j,key,ok,size=file.size(),digest=QString::fromLatin1(hash.result().toHex())]{
            if(!transfers.drafts.contains(j)||j->key!=key){QFile::remove(scratch.filePath(key+".jpg"));return;}
            if(!ok){fail(j,"Проверьте исходный файл или выберите оригинал");return;}
            if(j->probe&&!j->digest.isEmpty()&&j->digest!=digest){fail(j,"Файл изменён. Прикрепите его заново");return;}
            j->size=size;j->digest=digest;j->state="queued";changed(j);pump(false);
        },Qt::QueuedConnection);
    });
}

void Bridge::attach(QString path,QImage img) {
    if(accessToken.isEmpty()||!scratch.isValid())return;
    auto j=std::make_shared<Transfer>();j->server=viewId;j->id=uuid();j->path=path;j->name=QFileInfo(path).fileName();
    j->kind=ClientRules::attachmentKind(path);
    transfers.drafts.append(j);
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
