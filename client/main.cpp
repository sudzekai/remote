#include <QElapsedTimer>
#define NOMINMAX
#include <windows.h>
#include <dpapi.h>
#include <commdlg.h>
#include <QImageReader>
#include <QPainter>
#include <QPainterPath>
#include <QBuffer>
#include "theme.h"
#include "posters.h"
#include <QClipboard>
#include <QMimeData>
#include <QDateTime>
#include <QSaveFile>
#include <QTemporaryDir>
#include <QCryptographicHash>
#include <QStorageInfo>
#include <QRegularExpression>
#include <shellapi.h>
#include <QJsonArray>
#include <wrl.h>
#include "audio.h"
#include "rtc.h"
#include "update.h"
#include "tray.h"
#include "admin.h"
#include "markdown.h"
#include <QDesktopServices>
#include <QQuickTextDocument>
#include <QAbstractTextDocumentLayout>
#include "video.h"
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QScreen>
#include "compat.h"
#include <QSslSocket>
#include <QHostAddress>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSettings>
#include <QTimer>
#include <QIcon>
#include <QDir>
#include <QFile>
#include <QEvent>
#include "loopback.h"
using namespace Microsoft::WRL;

class Bridge : public QObject {
    Q_OBJECT
    QSslSocket *socket=nullptr;
    QTimer heartbeat,deadline;QElapsedTimer pingTime;
    QByteArray input,auth;
    QString host;
    bool upgraded=false,joined=false;
    QSettings settings{QCoreApplication::applicationDirPath()+"/Data/Remote.ini",QSettings::IniFormat};
    QSettings accounts{QCoreApplication::applicationDirPath()+"/Data/Accounts.ini",QSettings::IniFormat};
    struct Attachment {QString name,path;QByteArray data;};
    QList<Attachment> pendingFiles;
    std::unique_ptr<QIODevice> upload;
    static QByteArray thumbnail(QImageReader &reader){
        reader.setAutoTransform(true);
        auto sz=reader.size();
        if(!sz.isValid()||qint64(sz.width())*sz.height()>60000000)return {};
        reader.setScaledSize(sz.scaled(260,180,Qt::KeepAspectRatio));
        auto img=reader.read();if(img.isNull())return {};
        QByteArray thumb;QBuffer b(&thumb);b.open(QIODevice::WriteOnly);
        img.save(&b,"JPEG",62);
        return thumb.size()<=17000?thumb:QByteArray{};
    }
    void beginUpload(Attachment item){
        if(!item.path.isEmpty())upload=std::make_unique<QFile>(item.path);
        else{auto buffer=std::make_unique<QBuffer>();buffer->setData(item.data);upload=std::move(buffer);}
        if(!upload->open(QIODevice::ReadOnly)||upload->size()<=0||upload->size()>1024LL*1024*1024){finishFile("Нужен непустой файл до 1 ГБ");return;}
        total=upload->size();
        QImageReader reader(upload.get());
        auto thumb=thumbnail(reader);
        if(!upload->seek(0)){finishFile("Ошибка чтения файла");return;}
        emit fileStatus(true,"Отправка…");transferDeadline.start(35000);
        send({{"op","putFile"},{"size",total},{"name",item.name},{"text",QString::fromLatin1(thumb.toBase64())}});
    }
    std::unique_ptr<QSaveFile> download;
    qint64 total=0;
    QString cacheId,cacheScope;
    Posters posters{[this](QString id,QString jpg){emit posterReady(id,jpg);}};
    void reportCached(const QString &id,const QUrl &url){
        emit cached(id,url);
        static const QRegularExpression videos("\\.(mp4|mov|mkv|avi|webm)\\z",QRegularExpression::CaseInsensitiveOption);
        if(videos.match(url.toLocalFile()).hasMatch())posters.add(id,url);
    }
    std::unique_ptr<QTemporaryDir> mediaTemp;
    bool savingMedia=false;
    QDir mediaDir() const {return QDir(QCoreApplication::applicationDirPath()+"/Data/Cache");}
    bool picking=false;
    QTimer transferDeadline,keyPoll;
    int keys[3]={};bool held[3]={};
    void configureKeys(){
        for(int i=0;i<3;i++){
            keys[i]=sound(QString("key%1").arg(i),i==0?845:i==1?836:86);
            held[i]=Audio::pressed(keys[i]);
        }
        audio.talk(sound("ptt",0)?keys[2]:0);
    }
    Tray &tray;
    void finishFile(QString message){
        transferDeadline.stop();upload.reset();pendingFiles.clear();download.reset();total=0;
        cacheId.clear();savingMedia=false;emit fileStatus(false,message);
    }
    void filePart(QJsonObject obj){
        const auto op=obj["op"].toString();
        if(!total)return;
        if(op=="fileError"){finishFile("Проверьте размер файла, квоту и доступность вложения");return;}
        if(op=="fileDone"&&upload){
            if(!pendingFiles.isEmpty())beginUpload(pendingFiles.takeFirst());
            else finishFile("Отправлено");
            return;
        }
        transferDeadline.start(35000);
        if(op=="fileNext"&&upload){
            auto chunk=upload->read(96*1024);
            if(chunk.isEmpty()){cancelFile();return;}
            emit fileStatus(true,QString("Отправка  %1 %").arg(upload->pos()*100/total));
            QTimer::singleShot(27,socket,[this,chunk]{if(upload&&socket)socket->write("U"+chunk.toBase64()+'\n');});
        }else if(op=="filePiece"&&download){
            auto chunk=QByteArray::fromBase64(obj["data"].toString().toLatin1());
            if(chunk.isEmpty()||chunk.size()>96*1024||download->pos()+chunk.size()>total||download->write(chunk)!=chunk.size()){cancelFile();return;}
            if(obj["end"].toBool()){
                auto url=QUrl::fromLocalFile(download->fileName());
                if(download->pos()!=total||!download->commit()){finishFile("Ошибка сохранения");return;}
                if(!cacheId.isEmpty()){
                    auto id=cacheId;finishFile({});reportCached(id,url);
                }else{const bool openAfter=!savingMedia;const bool temp=mediaTemp&&QFileInfo(url.toLocalFile()).absolutePath()==mediaTemp->path();finishFile(temp?QString():QStringLiteral("Файл сохранён"));if(openAfter)emit fileSaved(url);}return;
            }
            emit fileStatus(true,QString("Загрузка  %1 %").arg(download->pos()*100/total));
            QTimer::singleShot(20,socket,[this]{if(download&&socket)socket->write("D\n");});
        }
    }
    QString pendingKey,currentKey,loginAddress,loginTls,loginName;
    QByteArray nextPassword;
    QString pick(bool save=false,QString initial={},bool theme=false){
        wchar_t path[32768]={};
        initial=QFileInfo(initial).fileName().left(200);
        initial.toWCharArray(path);
        OPENFILENAMEW dialog{};dialog.lStructSize=sizeof(dialog);dialog.hwndOwner=GetActiveWindow();
        if(theme)dialog.lpstrFilter=L"Remote (*.json)\0*.json\0\0";dialog.lpstrFile=path;dialog.nMaxFile=32768;
        dialog.Flags=OFN_NOCHANGEDIR|OFN_PATHMUSTEXIST|(save?OFN_OVERWRITEPROMPT:OFN_FILEMUSTEXIST);
        return (save?GetSaveFileNameW(&dialog):GetOpenFileNameW(&dialog))?QString::fromWCharArray(path):QString();
    }
    QByteArray protectedPassword;
    bool rememberAccount=false;
    static QString accountKey(QString address,QString tls,QString login,QString room){
        QJsonArray tuple{address.trimmed().toLower(),tls.trimmed().toLower(),login.trimmed().toLower()};
        if(!room.trimmed().isEmpty())tuple.append(room.trimmed().toLower());
        return "login/"+QString::fromLatin1(QJsonDocument(tuple).toJson(QJsonDocument::Compact).toHex());
    }
    static QByteArray protect(QByteArray data,const QString &key,bool encrypt){
        if(data.isEmpty())return {};
        auto salt=key.toUtf8();
        DATA_BLOB input{DWORD(data.size()),reinterpret_cast<BYTE*>(data.data())};
        DATA_BLOB entropy{DWORD(salt.size()),reinterpret_cast<BYTE*>(salt.data())};
        DATA_BLOB out{};
        BOOL ok=encrypt?CryptProtectData(&input,L"Remote",&entropy,nullptr,nullptr,CRYPTPROTECT_UI_FORBIDDEN,&out)
                       :CryptUnprotectData(&input,nullptr,&entropy,nullptr,nullptr,CRYPTPROTECT_UI_FORBIDDEN,&out);
        if(encrypt)SecureZeroMemory(input.pbData,input.cbData);
        if(!ok)return {};
        QByteArray result(reinterpret_cast<char*>(out.pbData),out.cbData);
        SecureZeroMemory(out.pbData,out.cbData);
        LocalFree(out.pbData);
        return result;
    }
    Audio audio{settings};
    Audio alerts{settings};
    QTimer endAlert;
    Audio preview{settings}; // Local output only. Never connected to the transport.
    QMediaDevices mediaDevices;
    QList<QAudioDevice> inputs=QMediaDevices::audioInputs(),outputs=QMediaDevices::audioOutputs();
    int savedDevice(bool out)const{
        const auto &list=out?outputs:inputs;
        auto id=settings.value(out?"sound/output":"sound/input").toByteArray();
        for(int i=0;i<list.size();++i)if(list[i].id()==id)return i+1;
        return 0;
    }
    QString timeKey;
    qint64 previousMs=0,checkpointMs=0;
    QElapsedTimer sessionClock;
    void recordVoice(bool active){
        if(active==sessionClock.isValid())return;
        if(active){
            sessionClock.start();
            checkpointMs=0;
        }else{
            previousMs+=sessionClock.elapsed();
            sessionClock.invalidate();
            settings.setValue(timeKey,previousMs);
            settings.sync();
        }
    }
    bool awake=false;
    Video video,webcam;
    RtcTransport rtc;
    QThreadPool previews;
    int previewGeneration=0;
    std::map<QString,std::unique_ptr<Video>> remoteVideo;
    QSet<QString> streams;
    QString user;
    int portNumber=443;
    void receiveMedia(const QByteArray &line){
        int i=line.indexOf('|');
        if(!joined||i<=0||i>32||line.size()<i+3)return;
        auto id=QString::fromLatin1(line.first(i));
        if(id==user)return;
        auto b=line.mid(i+1);
        if(b[0]=='V'||b[0]=='C'){
            const auto key=QString(QChar(b[0]))+id;
            auto it=remoteVideo.find(key);
            if(it!=remoteVideo.end()&&streams.contains(key))it->second->receive(b);
        }else if(b[0]=='A'||(b[0]=='S'&&streams.contains("V"+id)))audio.receive(id,b);
    }
    void read(){
        input+=socket->readAll();
        if(input.size()>24*1024*1024){closeRoom("Слишком большой пакет");return;}
        if(!upgraded){
            int end=input.indexOf("\r\n\r\n");
            if(end<0)return;
            if(input.startsWith("HTTP/1.1 101 ")||input.startsWith("HTTP/1.1 409 ")){
                const auto problem=versionError(input.first(end));
                if(!problem.isEmpty()){closeRoom(problem);return;}
            }
            if(!input.startsWith("HTTP/1.1 101 ")){closeRoom("Сервер отклонил подключение");return;}
            input.remove(0,end+4);upgraded=true;
            socket->write(auth);auth.clear();heartbeat.start(5000);
        }
        while(socket){
            int end=input.indexOf('\n');if(end<0)break;
            auto line=input.first(end);input.remove(0,end+1);
            if(!line.startsWith('{'))continue;
            auto obj=QJsonDocument::fromJson(line).object();
            auto op=obj["op"].toString();
            if(op.startsWith("file")){filePart(obj);continue;}
            if(op=="error"){closeRoom(obj["text"].toString());return;}
            deadline.start(45000);
            if(op=="serverInfo"){closeRoom("");emit eventData(obj.toVariantMap());return;}
            if(op=="welcome"){
                user=obj["id"].toString();
                auto scope=host+":"+QString::number(portNumber);
                auto sid=obj["serverId"].toString();
                if(!sid.isEmpty()&&sid!="legacy")scope+="/"+sid;
                cacheScope=scope+"/"+user; audio.identity(scope,user);
                timeKey="voiceMs/"+QString::fromLatin1(cacheScope.toUtf8().toHex());
                previousMs=qMax<qint64>(0,settings.value(timeKey).toLongLong());
                const auto previousKey=pendingKey;
                auto scoped=accountKey(loginAddress,loginTls,loginName,sid.isEmpty()?obj["name"].toString():"remote-server-id:"+sid+":saved-account-version-2");
                if(scoped!=pendingKey&&!protectedPassword.isEmpty()){
                    auto plain=protect(protectedPassword,pendingKey,false);
                    auto encrypted=plain.isEmpty()?QByteArray():protect(plain,scoped,true);
                    plain.fill(0);
                    if(!encrypted.isEmpty()){protectedPassword=encrypted;pendingKey=scoped;}
                }
                if(!pendingKey.isEmpty()){currentKey=pendingKey;
                    if(!rememberAccount)accounts.remove(pendingKey);
                    else if(!protectedPassword.isEmpty())accounts.setValue(pendingKey,protectedPassword);
                    if(previousKey!=pendingKey){accounts.sync();if(accounts.status()==QSettings::NoError)accounts.remove(previousKey);}
                    accounts.sync();
                    obj["remembered"]=rememberAccount&&!protectedPassword.isEmpty()&&accounts.status()==QSettings::NoError;
                    pendingKey.clear();protectedPassword.clear();
                }
            }
            if(op=="profileResult"&&obj["action"]=="password"){
                if(!nextPassword.isEmpty()&&obj["ok"].toBool()){accounts.setValue(currentKey,nextPassword);accounts.sync();}
                nextPassword.clear();
            }
            if(op=="pong"&&pingTime.isValid()){emit latency(int(pingTime.elapsed()));pingTime.invalidate();}
            if(op=="rtc"){rtc.fromServer(obj);continue;}
            if(op=="demand"){
                video.audience(obj["screen"].toBool());webcam.audience(obj["camera"].toBool());continue;
            }
            if(op=="people"){
                const auto l=obj["video"].toObject();
                for(auto src:{&video,&webcam}){
                    src->maxHeight=std::clamp(l["Height"].toInt(1440),360,1440);
                    src->maxFPS=std::clamp(l["FPS"].toInt(60),5,60);
                    src->maxRate=1000000*std::clamp(l["Mbps"].toInt(20),1,20);
                }
                audio.presence(obj["list"].toVariant().toList());
                bool inRoom=false;
                QSet<QString> now;
                for(auto entry:obj["list"].toArray()){
                    const auto m=entry.toObject();const auto id=m["id"].toString();
                    if(id==user)inRoom=m["voice"].toBool();
                    if(m["screen"].toBool())now.insert("V"+id);
                    if(m["camera"].toBool())now.insert("C"+id);
                }
                recordVoice(joined&&inRoom);
                if(streams.contains("V"+user)&&!now.contains("V"+user)&&video.sharing){
                    video.stop();audio.stopDesktop();emit ended();
                }
                if(streams.contains("C"+user)&&!now.contains("C"+user)&&webcam.sharing){
                    webcam.stop();emit cameraEnded();
                }
                const auto started=now-streams;
                bool screenStarted=false,cameraStarted=false;
                for(const auto &key:started){
                    if(key.startsWith('V'))screenStarted=true;
                    if(key.startsWith('C'))cameraStarted=true;
                }
                if(screenStarted)audio.streamCue(false);
                if(cameraStarted)audio.streamCue(true);
                streams=now;
                std::erase_if(remoteVideo,[this](auto &v){return !streams.contains(v.first);});
            }
            if(op=="busy"){video.stop();audio.stopDesktop();emit ended();emit note("Экран уже занят");}
            if(op!="pong")emit eventData(obj.toVariantMap());
        }
    }
public:
    ~Bridge() override {cancelPreviews();previews.waitForDone();rtc.stop();recordVoice(false);keepAwake(false);}
    Q_INVOKABLE QVariantList voiceTime(){
        const auto ms=sessionClock.isValid()?sessionClock.elapsed():0;
        if(ms-checkpointMs>=30000){
            checkpointMs=ms;
            settings.setValue(timeKey,previousMs+ms);
            settings.sync();
        }
        return {ms/1000,(previousMs+ms)/1000};
    }
    Q_INVOKABLE void keepAwake(bool enable){
        if(awake==enable)return;
        if(SetThreadExecutionState(ES_CONTINUOUS|(enable?(ES_SYSTEM_REQUIRED|ES_DISPLAY_REQUIRED):0)))
            awake=enable;
    }
    explicit Bridge(Tray &controller):tray(controller){
        connect(&mediaDevices,&QMediaDevices::audioInputsChanged,this,[this]{
            inputs=QMediaDevices::audioInputs();
            emit devicesChanged(false,true);
        });
        connect(&mediaDevices,&QMediaDevices::audioOutputsChanged,this,[this]{
            outputs=QMediaDevices::audioOutputs();
            auto d=outputs.value(savedDevice(true)-1);
            bool ok=audio.selectOutput(d)&&preview.selectOutput(d);
            emit devicesChanged(true,ok);
        });
        previews.setMaxThreadCount(2);
        auto screensChanged=[this]{emit displaysChanged();};
        connect(qGuiApp,&QGuiApplication::screenAdded,this,screensChanged);
        connect(qGuiApp,&QGuiApplication::screenRemoved,this,screensChanged);
        connect(qGuiApp,&QGuiApplication::primaryScreenChanged,this,screensChanged);
        endAlert.setSingleShot(true);
        connect(&endAlert,&QTimer::timeout,this,[this]{alerts.leave();});
        configureKeys();
        connect(&keyPoll,&QTimer::timeout,this,[this]{
            if(!joined)return;
            for(int i=0;i<3;i++){
                bool on=Audio::pressed(keys[i]);
                if(on!=held[i]){held[i]=on;if(on||i==2)emit shortcut(i,on);}
            }
        });
        keyPoll.start(20);
        transferDeadline.setSingleShot(true);
        connect(&transferDeadline,&QTimer::timeout,this,&Bridge::cancelFile);
        auto out=outputs.value(savedDevice(true)-1);
        audio.selectOutput(out);preview.selectOutput(out);
        for(auto a:{&audio,&preview}){
            a->setMaster(sound("master",100));
            a->setInputLevels(sound("gain",100),sound("gate",-70));
        }
        rtc.signalServer=[this](QVariantMap data){if(joined)send(data);};
        rtc.receive=[this](const QByteArray &packet){receiveMedia(packet);};
        rtc.feedback=[this](bool cam,bool key,int loss){(cam?webcam:video).feedback(key,loss);};
        rtc.failed=[this]{if(joined)emit mediaFailed();};
        auto transport=[this](const QByteArray &data){
            if(joined&&!data.isEmpty()&&(data[0]!='S'||video.wanted))rtc.publish(data);
        };
        connect(&audio,&Audio::packet,this,transport);
        connect(&video,&Video::packet,this,transport);
        connect(&webcam,&Video::packet,this,transport);
        connect(&webcam,&Video::failed,this,[this](QString reason){stopCamera();emit note(reason);});
        connect(&video,&Video::stats,this,&Bridge::stats);
        connect(&audio,&Audio::failed,this,[this]{emit note("Звук источника недоступен");});
        connect(&video,&Video::failed,this,[this](QString why){stopShare();emit note(why);});
        connect(&heartbeat,&QTimer::timeout,this,[this]{if(socket){pingTime.start();socket->write("{\"op\":\"ping\"}\n");}});
        connect(&deadline,&QTimer::timeout,this,[this]{closeRoom("Сервер не отвечает");});
    }
    Q_INVOKABLE void copyCode(QString code){QGuiApplication::clipboard()->setText(code);}
    Q_INVOKABLE QVariantMap formatChat(QString text,QVariantMap members,QString self,bool reveal){
        bool mentioned=false;
        auto html=RemoteMarkdown::render(text,members,self,&mentioned,reveal);
        return {{"html",html},{"mentioned",mentioned}};
    }
    // Qt rich text has no rounded inline backgrounds. Use the actual shaped
    // lines, including wrapped mentions and table cells, to place the badges.
    Q_INVOKABLE QVariantList mentionRects(QQuickTextDocument *item){
        QVariantList result;
        auto doc=item?item->textDocument():nullptr;
        if(!doc)return result;
        for(auto block=doc->begin();block.isValid();block=block.next()){
            for(auto it=block.begin();!it.atEnd();++it){
                auto frag=it.fragment();
                auto style=frag.charFormat();
                if(style.isAnchor()||!style.hasProperty(QTextFormat::ForegroundBrush)||!frag.text().startsWith('@'))continue;
                auto origin=doc->documentLayout()->blockBoundingRect(block).topLeft();
                auto layout=block.layout();
                const int start=frag.position()-block.position(),end=start+frag.length();
                for(int n=0;n<layout->lineCount();++n){
                    auto line=layout->lineAt(n);
                    int left=qMax(start,line.textStart()),right=qMin(end,line.textStart()+line.textLength());
                    if(right<=left)continue;
                    auto x1=line.cursorToX(left),x2=line.cursorToX(right);
                    result.append(QVariantMap{{"x",origin.x()+qMin(x1,x2)},{"y",origin.y()+line.y()},
                        {"w",qAbs(x2-x1)},{"h",line.height()},{"color",style.foreground().color()}});
                }
            }
        }
        return result;
    }
    Q_INVOKABLE bool openChatLink(QString link){
        auto url=RemoteMarkdown::webLink(link);
        return !url.isEmpty()&&QDesktopServices::openUrl(QUrl(url,QUrl::StrictMode));
    }
    Q_INVOKABLE QString saved(){return settings.value("servers","").toString();}
    Q_INVOKABLE bool stored(QString address,QString tls,QString login,QString room){
        return !login.isEmpty()&&accounts.contains(accountKey(address,tls,login,room));
    }
    Q_INVOKABLE void forget(QString address,QString tls,QString login,QString room){
        accounts.remove(accountKey(address,tls,login,room));accounts.sync();
    }
    Q_INVOKABLE QVariantMap customTheme(){return Themes::decode(settings.value("style/custom").toByteArray());}
    Q_INVOKABLE int themeIndex(){return std::clamp(settings.value("style/selected",night()?0:1).toInt(),0,4);}
    Q_INVOKABLE void selectTheme(int index,bool dark){
        settings.setValue("style/selected",index);setNight(dark);
    }
    Q_INVOKABLE QVariantMap loadTheme(){
        auto name=pick(false,{},true);if(name.isEmpty())return {{"cancel",true}};
        QFile f(name);
        if(!f.open(QIODevice::ReadOnly))return {};
        auto bytes=f.read(16385);
        auto map=Themes::decode(bytes);
        if(!map.isEmpty())settings.setValue("style/custom",bytes);
        return map;
    }
    Q_INVOKABLE bool exportTheme(QVariantMap data){
        auto path=pick(true,"Remote.json",true);
        if(path.isEmpty())return false;
        if(!path.endsWith(".json",Qt::CaseInsensitive))return false;
        QSaveFile file(path);auto bytes=QJsonDocument::fromVariant(data).toJson();
        return file.open(QIODevice::WriteOnly)&&file.write(bytes)==bytes.size()&&file.commit();
    }
    Q_INVOKABLE bool night(){return settings.value("night",true).toBool();}
    Q_INVOKABLE void setNight(bool on){settings.setValue("night",on);}
    Q_INVOKABLE void save(QString s){settings.setValue("servers",s);settings.sync();}
    Q_INVOKABLE void closeRoom(QString why){
        recordVoice(false);keepAwake(false);previousMs=0;
        posters.clear();cacheScope.clear();pendingKey.clear();protectedPassword.clear();finishFile({});
        nextPassword.clear();currentKey.clear();joined=false;rtc.stop();preview.leave();audio.leave();video.stop();webcam.stop();remoteVideo.clear();streams.clear();user.clear();
        if(socket){auto s=socket;socket=nullptr;s->disconnect(this);s->abort();s->deleteLater();}
        heartbeat.stop();deadline.stop();input.clear();auth.clear();upgraded=false;
        emit offline(why);
    }
    Q_INVOKABLE void login(QString address,QString tls,QVariantMap credentials,bool remember){
        closeRoom("");
        QUrl u("https://"+address.trimmed());
        if(!u.isValid()||u.host().isEmpty()||!u.path().isEmpty()||!u.userInfo().isEmpty()||u.hasQuery()||u.hasFragment()||u.port(443)<1){emit offline("Проверьте адрес и порт");return;}
        host=QHostAddress(u.host()).isNull()?u.host():tls.trimmed();
        if(host.isEmpty())host=u.host();
        if(host.contains('\r')||host.contains('\n')){emit offline("Проверьте имя TLS");return;}
        loginAddress=address;loginTls=tls;loginName=credentials.value("login").toString();
        auto sid=credentials.value("serverId").toString();
        pendingKey=accountKey(address,tls,loginName,sid.isEmpty()?credentials.value("server").toString():"remote-server-id:"+sid+":saved-account-version-2");
        rememberAccount=remember;
        if(credentials.value("op")=="lookup"){pendingKey.clear();}
        else if(credentials.value("password").toString().isEmpty()){
            if(credentials.value("op")!="login"){closeRoom("Введите пароль");return;}
            protectedPassword=accounts.value(pendingKey).toByteArray();
            auto plain=protect(protectedPassword,pendingKey,false);
            if(plain.isEmpty()){closeRoom("Сохранённый пароль недоступен. Введите его ещё раз.");return;}
            credentials["password"]=QString::fromUtf8(plain);
            SecureZeroMemory(plain.data(),plain.size());
        }else if(remember){
            protectedPassword=protect(credentials.value("password").toString().toUtf8(),pendingKey,true);
        }
        auth=QJsonDocument::fromVariant(credentials).toJson(QJsonDocument::Compact)+'\n';
        portNumber=u.port(443);openSocket(u.host(),portNumber);
    }
    void openSocket(QString destination,int port){
        socket=new QSslSocket(this);
        connect(socket,&QSslSocket::readyRead,this,&Bridge::read);
        connect(socket,&QSslSocket::encrypted,this,[this]{
            socket->write("GET /room HTTP/1.1\r\nHost: "+host.toUtf8()+"\r\nConnection: Upgrade\r\nUpgrade: remote-v1\r\nX-Remote-Version: " REMOTE_VERSION "\r\n\r\n");
        });
        connect(socket,&QSslSocket::errorOccurred,this,[this](auto){if(socket)closeRoom(socket->errorString());});
        deadline.start(15000);
        socket->connectToHostEncrypted(destination,port,host);
    }
    Q_INVOKABLE void passwordChange(QString id,QString old,QString password){
        nextPassword.clear();
        if(id==user&&rememberAccount)nextPassword=protect(password.toUtf8(),currentKey,true);
        send({{"op","password"},{"target",id},{"password",password},{"text",old}});
    }
    Q_INVOKABLE void cancelFile(){if(total)send({{"op","cancelFile"}});finishFile("Передача прервана");}
    Q_INVOKABLE void sendFile(){
        if(total||!socket)return;
        QPointer<QSslSocket> owner=socket;
        picking=true;auto path=pick();picking=false;if(path.isEmpty()||!owner||socket!=owner)return;
        beginUpload({QFileInfo(path).fileName(),path,{}});
    }
    Q_INVOKABLE bool pasteAttachment(){
        auto mime=QGuiApplication::clipboard()->mimeData();
        if(!mime)return false;
        QList<Attachment> files;
        if(mime->hasUrls()){
            for(const auto &url:mime->urls()){
                if(!url.isLocalFile())continue;
                QFileInfo f(url.toLocalFile());
                if(!f.isFile()||!f.isReadable()||f.size()<=0||f.size()>1024LL*1024*1024){
                    emit note("Выберите непустые файлы до 1 ГБ каждый");return true;
                }
                files.append(Attachment{f.fileName(),f.absoluteFilePath(),{}});
            }
        }
        if(files.isEmpty()&&!mime->hasImage())return false;
        if(total||!pendingFiles.isEmpty()){emit note("Дождитесь окончания передачи");return true;}
        if(files.isEmpty()){
            auto image=QGuiApplication::clipboard()->image();
            if(image.isNull()){emit note("Не удалось прочитать изображение");return true;}
            QByteArray png;QBuffer buf(&png);buf.open(QIODevice::WriteOnly);
            if(!image.save(&buf,"PNG")||png.size()>1024LL*1024*1024){emit note("Не удалось подготовить PNG до 1 ГБ");return true;}
            files.append(Attachment{"Remote-"+QDateTime::currentDateTime().toString("yyyyMMdd-HHmmss")+".png",{},png});
        }
        QStringList names;
        for(const auto &item:files)names<<item.name;
        QBuffer buf(&files.first().data);buf.open(QIODevice::ReadOnly);
        QImageReader reader;
        if(files.first().path.isEmpty())reader.setDevice(&buf);
        else reader.setFileName(files.first().path);
        auto thumb=thumbnail(reader);
        pendingFiles=std::move(files);
        emit confirmPaste(names,thumb.isEmpty()?QString():"data:image/jpeg;base64,"+QString::fromLatin1(thumb.toBase64()));
        return true;
    }
    Q_INVOKABLE void resolvePaste(bool accepted){
        if(total)return;
        if(!accepted||!socket||!upgraded){pendingFiles.clear();return;}
        if(!pendingFiles.isEmpty())beginUpload(pendingFiles.takeFirst());
    }
    Q_INVOKABLE qint64 cacheBytes(bool erase){
        if(erase)posters.clear();
        auto dir=mediaDir();qint64 bytes=0;
        if(!dir.exists()||QFileInfo(dir.path()).isSymLink()||QFileInfo(dir.path()).isJunction())return 0;
        static const QRegularExpression names("^[0-9a-f]{64}[.](png|jpg|jpeg|gif|bmp|webp|mp4|mov|mkv|avi|webm)$");
        for(const auto &f:dir.entryInfoList(QDir::Files|QDir::NoSymLinks)){
            if(!names.match(f.fileName()).hasMatch())continue;
            if(!erase||!dir.remove(f.fileName()))bytes+=f.size();
        }
        return bytes;
    }
    QString cachePath(const QString &id,const QString &ext)const{
        auto key=QCryptographicHash::hash((cacheScope+"/"+id).toUtf8(),QCryptographicHash::Sha256).toHex();
        return mediaDir().filePath(QString::fromLatin1(key)+"."+ext);
    }
    static bool copyOriginal(const QString &from,const QString &to){
        if(QFileInfo(from)==QFileInfo(to))return true;
        QFile in(from);QSaveFile out(to);
        if(!in.open(QIODevice::ReadOnly)||!out.open(QIODevice::WriteOnly))return false;
        while(!in.atEnd()){
            auto block=in.read(256*1024);
            if(block.isEmpty()||out.write(block)!=block.size())return false;
        }
        return in.error()==QFileDevice::NoError&&out.commit();
    }
    Q_INVOKABLE bool mediaAction(QString id,QString name,qint64 size,bool save){
        static const QRegularExpression ids("\\A[a-f0-9]{32}\\z"),formats("\\A(png|jpg|jpeg|gif|bmp|webp|mp4|mov|mkv|avi|webm)\\z");
        const auto ext=QFileInfo(name).suffix().toLower();
        if(!socket||cacheScope.isEmpty()||!ids.match(id).hasMatch()||!formats.match(ext).hasMatch()||size<=0||size>(1LL<<30))return true;
        if(picking)return false;
        const auto source=cachePath(id,ext);
        const QFileInfo f(source),dir(mediaDir().path());
        const bool stored=!dir.isSymLink()&&!dir.isJunction()&&!f.isSymLink()&&f.isFile()&&f.size()==size;
        if(!stored&&(total||!pendingFiles.isEmpty()))return false;
        QString path;
        if(save){
            QPointer<QSslSocket> owner=socket;
            name.replace(QRegularExpression("[\\\\/:*?\"<>|\\x00-\\x1f]"),"_");
            picking=true;path=pick(true,name);picking=false;
            if(path.isEmpty()||!owner||socket!=owner)return true;
            if(stored){
                emit note(copyOriginal(source,path)?"Файл сохранён":"Ошибка сохранения");
                return true;
            }
        }else if(stored){
            emit fileSaved(QUrl::fromLocalFile(source));return true;
        }else{
            mediaTemp=std::make_unique<QTemporaryDir>();
            if(!mediaTemp->isValid()){emit note("Не удалось создать временную папку");return true;}
            path=mediaTemp->filePath(id+"."+ext);
        }
        savingMedia=save;
        receiveFile(id,size,path);
        return true;
    }
    Q_INVOKABLE bool prefetch(QString id,QString name,qint64 size){
        if(total||picking||!pendingFiles.isEmpty()||!socket||cacheScope.isEmpty())return false;
        static const QRegularExpression ids("^[a-f0-9]{32}$"),formats("^(png|jpg|jpeg|gif|bmp|webp|mp4|mov|mkv|avi|webm)$");
        auto ext=QFileInfo(name).suffix().toLower();
        if(!ids.match(id).hasMatch()||!formats.match(ext).hasMatch()||size<=0||size>(1LL<<30))return true;
        auto dir=mediaDir();
        if(!dir.mkpath(".")||QFileInfo(dir.path()).isSymLink()||QFileInfo(dir.path()).isJunction())return true;
        auto path=cachePath(id,ext);
        QFileInfo f(path);
        if(f.isSymLink())return true;
        if(f.isFile()&&f.size()==size){reportCached(id,QUrl::fromLocalFile(path));return true;}
        if(cacheBytes(false)+size>(2LL<<30)||QStorageInfo(dir.path()).bytesAvailable()<size+(256LL<<20))return true;
        download=std::make_unique<QSaveFile>(path);
        if(!download->open(QIODevice::WriteOnly)){download.reset();return true;}
        total=size;cacheId=id;transferDeadline.start(35000);
        emit fileStatus(true,"Предзагрузка медиа…");
        send({{"op","getFile"},{"target",id}});
        return true;
    }
    Q_INVOKABLE void getFile(QString id,QString name,qint64 size){
        if(total||!socket||size<=0||size>1024LL*1024*1024)return;
        QPointer<QSslSocket> owner=socket;
        name.replace(QRegularExpression("[\\\\/:*?\"<>|\\x00-\\x1f]"),"_");
        picking=true;auto path=pick(true,name);picking=false;if(path.isEmpty()||!owner||owner!=socket)return;
        receiveFile(id,size,path);
    }
    void receiveFile(const QString &id,qint64 size,const QString &path){
        download=std::make_unique<QSaveFile>(path);
        if(!download->open(QIODevice::WriteOnly)){finishFile("Не удалось открыть файл");return;}
        total=size;emit fileStatus(true,"Загрузка…");transferDeadline.start(35000);
        send({{"op","getFile"},{"target",id}});
    }
    Q_INVOKABLE void messageSound(bool mention){
        if(joined){audio.messageCue(mention);return;}
        if(sound("headphonesMuted",0)||!sound("master",100)||endAlert.isActive())return;
        alerts.setMaster(sound("master",100));
        alerts.selectOutput(outputs.value(savedDevice(true)-1));
        if(alerts.join()){alerts.messageCue(mention);endAlert.start(600);}
    }
    Q_INVOKABLE QStringList speakers()const{return audio.speakers();}
    Q_INVOKABLE void option(QString key,int value){settings.setValue("sound/"+key,value);settings.sync();configureKeys();}
    Q_INVOKABLE void notifications(int mode){settings.setValue("sound/notifications",mode);}
    Q_INVOKABLE QString roundAvatar(QString data){
        return roundedImage(data,192,192,192*.28,QSize(512,512));
    }
    Q_INVOKABLE QString roundBanner(QString data,int width,int height,int radius){
        if(width<1||height<1||width>600||height>300)return {};
        return roundedImage(data,width*2,height*2,radius*2,QSize(1200,600));
    }
    static QString roundedImage(const QString &data,int width,int height,qreal radius,QSize bounds){
        QByteArray raw=QByteArray::fromBase64(data.toLatin1());
        QBuffer source(&raw);source.open(QIODevice::ReadOnly);
        QImageReader reader(&source,"JPEG");
        const auto size=reader.size();
        if(!size.isValid()||size.width()>bounds.width()||size.height()>bounds.height())return {};
        auto image=reader.read();
        if(image.isNull())return {};
        const auto crop=QSizeF(width,height).scaled(image.size(),Qt::KeepAspectRatio);
        const QRectF region((image.width()-crop.width())/2,(image.height()-crop.height())/2,crop.width(),crop.height());
        QImage photo(width,height,QImage::Format_ARGB32_Premultiplied);
        photo.fill(Qt::transparent);
        QPainter painter(&photo);
        painter.setRenderHints(QPainter::Antialiasing|QPainter::SmoothPixmapTransform);
        QPainterPath mask;
        mask.addRoundedRect(QRectF(photo.rect()),radius,radius);
        painter.setClipPath(mask);
        painter.drawImage(QRectF(photo.rect()),image,region);
        painter.end();
        QByteArray png;QBuffer output(&png);output.open(QIODevice::WriteOnly);
        if(!photo.save(&output,"PNG"))return {};
        return "data:image/png;base64,"+QString::fromLatin1(png.toBase64());
    }
    Q_INVOKABLE QVariantMap selectImage(bool banner){
        const QSize bounds=banner?QSize(1200,600):QSize(512,512);
        const int limit=(banner?384:192)*1024;
        auto name=pick();if(name.isEmpty())return {};
        QImageReader reader(name);reader.setAutoTransform(true);
        QSize size=reader.size();
        if(!size.isValid()||qint64(size.width())*size.height()>80000000)return {{"error","Выберите изображение до 80 Мп"}};
        if(size.width()>bounds.width()||size.height()>bounds.height())reader.setScaledSize(size.scaled(bounds,Qt::KeepAspectRatio));
        auto image=reader.read();
        if(image.isNull())return {{"error","Не удалось открыть изображение"}};
        if(image.width()>bounds.width()||image.height()>bounds.height())image=image.scaled(bounds,Qt::KeepAspectRatio,Qt::SmoothTransformation);
        for(int quality:{87,72,55,40,25}){
            QByteArray jpg;QBuffer b(&jpg);b.open(QIODevice::WriteOnly);
            if(!image.save(&b,"JPEG",quality))break;
            if(jpg.size()<=limit)return {{"data",QString::fromLatin1(jpg.toBase64())}};
        }
        return {{"error","Не удалось сжать изображение"}};
    }
    Q_INVOKABLE QString avatar(){
        const auto result=selectImage(false);
        if(!result.contains("data"))return result.value("error").toString();
        send({{"op","avatar"},{"text",result.value("data")}});
        return "Загрузка…";
    }
    Q_INVOKABLE void send(QVariantMap data){
        if(socket&&upgraded)socket->write(QJsonDocument::fromVariant(data).toJson(QJsonDocument::Compact)+'\n');
    }
    static QString screenKey(QScreen *display){
        auto serial=display->serialNumber();
        if(serial.isEmpty()||serial=="0")return display->name();
        for(auto other:QGuiApplication::screens())
            if(other!=display&&other->model()==display->model()&&other->serialNumber()==serial)return display->name();
        return display->model()+"/"+serial;
    }
    Q_INVOKABLE QVariantList displays()const{
        QVariantList result{QVariantMap{{"name","Основной экран"},{"key",""}}};
        int i=0;
        for(auto display:QGuiApplication::screens()){
            auto size=display->size()*display->devicePixelRatio();
            auto title=QString("%1 · %2   %3 × %4").arg(++i).arg(display->model().isEmpty()?display->name():display->model()).arg(size.width()).arg(size.height());
            result.append(QVariantMap{{"name",title},{"key",screenKey(display)}});
        }
        return result;
    }
    Q_INVOKABLE QString overlayDisplay()const{return settings.value("overlay/display").toString();}
    Q_INVOKABLE void chooseDisplay(QString key){settings.setValue("overlay/display",key);settings.sync();}
    Q_INVOKABLE void keepOverlay(QWindow *window,int edge,int offset,bool overlay){
        if(!window||!window->isVisible())return;
        auto display=QGuiApplication::primaryScreen();
        const auto key=overlay?overlayDisplay():QString();
        for(auto screen:QGuiApplication::screens())if(!key.isEmpty()&&screenKey(screen)==key){display=screen;break;}
        if(!display)return;
        if(window->screen()!=display)window->setScreen(display);
        const QRect area=display->availableGeometry().adjusted(12,12,-12,-12);
        const int dx=qMax(0,area.width()-window->width()),dy=qMax(0,area.height()-window->height());
        const int percent=qBound(0,offset,100);
        const QPoint pos=area.topLeft()+QPoint(edge<2?edge*dx:dx*percent/100,
                                              edge<2?dy*percent/100:(edge-2)*dy);
        if(window->position()!=pos)window->setPosition(pos);
        auto hwnd=reinterpret_cast<HWND>(window->winId());
        if(IsIconic(hwnd)||!IsWindowVisible(hwnd))ShowWindow(hwnd,SW_SHOWNOACTIVATE);
        if(!(GetWindowLongPtrW(hwnd,GWL_EXSTYLE)&WS_EX_TOPMOST)||GetWindow(hwnd,GW_HWNDPREV))
            SetWindowPos(hwnd,HWND_TOPMOST,0,0,0,0,SWP_NOMOVE|SWP_NOSIZE|SWP_NOACTIVATE|SWP_NOOWNERZORDER);
    }
    Q_INVOKABLE void requestFrame(QString key){
        if(!joined||!streams.contains(key)||!key.startsWith('V'))return;
        Video *v=&video;
        if(key!="V"+user){
            auto &remote=remoteVideo[key];
            if(!remote)remote=std::make_unique<Video>();
            v=remote.get();
        }
        v->thumbnail=[this,key](QImage img){
            auto uri=[&](int size){
                QByteArray bytes;QBuffer buf(&bytes);buf.open(QIODevice::WriteOnly);
                img.scaledToWidth(size,Qt::SmoothTransformation).save(&buf,"JPEG",78);
                return QString("data:image/jpeg;base64,")+QString::fromLatin1(bytes.toBase64());
            };
            if(!img.isNull()){
                if(key!="V"+user)send({{"op","stillDone"},{"stills",QStringList{key}}});
                emit snapshot(key,uri(400),uri(24));
            }
        };
    }
    Q_INVOKABLE int screenVolume(QString id){return audio.level("screen/"+id);}
    Q_INVOKABLE void screenGain(QString id,int value){audio.screenGain(id,value);emit screenLevelChanged(id,screenVolume(id));}
    Q_INVOKABLE void detachSink(QVideoSink *sink){
        video.detach(sink);webcam.detach(sink);
        for(auto &[key,source]:remoteVideo)source->detach(sink);
    }
    Q_INVOKABLE void attach(QString key,QVideoSink *sink){
        if(!joined||!streams.contains(key))return;
        if(key=="V"+user)video.output(sink);
        else if(key=="C"+user)webcam.output(sink);
        else{
            auto &v=remoteVideo[key];
            if(!v)v=std::make_unique<Video>();
            v->output(sink);
        }
    }
    Q_INVOKABLE QStringList cameras(){
        QStringList names;
        for(auto &device:QMediaDevices::videoInputs())names<<device.description();
        return names;
    }
    Q_INVOKABLE bool startCamera(int index){
        auto devices=QMediaDevices::videoInputs();
        if(!joined||!webcam.webcam(devices.value(index))){emit note("Нет доступной веб-камеры");return false;}
        send({{"op","camera"},{"value",true}});return true;
    }
    Q_INVOKABLE void stopCamera(){
        if(webcam.sharing)send({{"op","camera"},{"value",false}});
        webcam.stop();emit cameraEnded();
    }
    Q_INVOKABLE void cancelPreviews(){++previewGeneration;previews.clear();}
    Q_INVOKABLE QVariantList sources(){cancelPreviews();return video.sources();}
    Q_INVOKABLE void previewSource(int index){
        auto grab=video.preview(index);
        if(!grab)return;
        previews.start([this,index,gen=previewGeneration,grab]{
            auto image=grab();
            QByteArray jpeg;QBuffer buf(&jpeg);buf.open(QIODevice::WriteOnly);
            if(!image.isNull())image.save(&buf,"JPEG",78);
            QMetaObject::invokeMethod(this,[this,index,gen,jpeg]{
                if(gen==previewGeneration)emit sourcePreview(index,jpeg.isEmpty()?QString():"data:image/jpeg;base64,"+QString::fromLatin1(jpeg.toBase64()));
            },Qt::QueuedConnection);
        });
    }
    Q_INVOKABLE int sound(QString key,int fallback){
        return settings.value("sound/"+key,fallback).toInt();
    }
    Q_INVOKABLE int deviceIndex(bool out){return savedDevice(out);}
    Q_INVOKABLE QStringList devices(bool out){
        QStringList result{"По умолчанию"};
        for(auto d:(out?outputs:inputs))result<<d.description();
        return result;
    }
    Q_INVOKABLE bool chooseDevice(bool out,int index){
        const auto &list=out?outputs:inputs;
        if(index<0||index>list.size())return false;
        auto d=list.value(index-1);
        if(out){
            if(!audio.selectOutput(d))return false;
            if(!preview.selectOutput(d)){audio.selectOutput(outputs.value(savedDevice(true)-1));return false;}
        }
        settings.setValue(out?"sound/output":"sound/input",d.id());
        settings.sync();
        return true;
    }
    Q_INVOKABLE void levels(int gain,int db){
        settings.setValue("sound/gain",gain);settings.setValue("sound/gate",db);
        audio.setInputLevels(gain,db);preview.setInputLevels(gain,db);
    }
    Q_INVOKABLE void noise(bool enabled){settings.setValue("sound/noise",int(enabled));}
    Q_INVOKABLE bool muted(QString id){return audio.muted(id);}
    Q_INVOKABLE void muteUser(QString id,bool on){audio.muteUser(id,on);}
    Q_INVOKABLE int volume(QString id){return audio.level(id);}
    Q_INVOKABLE void setVolume(QString id,int value){audio.change(id,value);}
    Q_INVOKABLE void master(int value){settings.setValue("sound/master",value);audio.setMaster(value);preview.setMaster(value);}
    Q_INVOKABLE bool testMic(QString device,bool rn){
        preview.leave();
        audio.stopMic();
        if(preview.join()&&preview.startMic(device,rn,true))return true;
        preview.leave();return false;
    }
    Q_INVOKABLE bool testNoise(bool on){return preview.setSuppression(on);}
    Q_INVOKABLE float testLevel(){return preview.testLevel();}
    Q_INVOKABLE void stopTest(){preview.leave();}
    Q_INVOKABLE QString inputId(int index){return QString::fromLatin1(inputs.value(index-1).id().toHex());}
    Q_INVOKABLE bool isKrisp(int index){
        return (index>0?inputs.value(index-1):QMediaDevices::defaultAudioInput()).description().contains("Krisp",Qt::CaseInsensitive);
    }
    Q_INVOKABLE void deafen(bool muted){
        audio.deafen(muted);send({{"op","deaf"},{"value",muted}});
        if(muted)send({{"op","mute"},{"value",true}});
    }
    Q_INVOKABLE bool join(bool on,bool mutedOutput){
        if(on)audio.deafen(mutedOutput);
        if(on&&!audio.join()){emit note("Не удалось открыть устройство вывода звука");return false;}
        if(on&&!rtc.start()){audio.leave();emit note("Не найден RemoteMedia.exe");return false;}
        if(!on){rtc.stop();recordVoice(false);keepAwake(false);stopShare();stopCamera();remoteVideo.clear();audio.leave();}
        joined=on;
        if(!on||mutedOutput)send({{"op","mute"},{"value",true}});
        send({{"op","voice"},{"value",on},{"deaf",mutedOutput}});
        return joined;
    }
    Q_INVOKABLE bool mic(bool on,QString device,bool rn){
        if(!on)audio.stopMic();
        else if(!audio.startMic(device,rn)){emit note("Микрофон недоступен");on=false;}
        send({{"op","mute"},{"value",!on}});
        return on;
    }
    Q_INVOKABLE bool share(int source,int height,int fps,bool sound){
        if(!joined||!video.start(source,height,fps)){emit note("Источник недоступен");return false;}
        send({{"op","share"},{"value",true}});
        if(sound)audio.startDesktop(video.soundProcess(source));
        return true;
    }
    Q_INVOKABLE void stopShare(){
        if(video.sharing)send({{"op","share"},{"value",false}});
        video.stop();audio.stopDesktop();emit ended();
    }
signals:
    void displaysChanged();
    void sourcePreview(int index,QString image);
    void mediaFailed();
    void devicesChanged(bool output,bool ok);
    void screenLevelChanged(QString id,int value);
    void shortcut(int index,bool down);
    void confirmPaste(QStringList names,QString preview);
    void latency(int ms);
    void snapshot(QString key,QString image,QString blur);
    void cached(QString id,QUrl url);
    void posterReady(QString id,QString jpeg);
    void fileStatus(bool busy,QString text);
    void fileSaved(QUrl url);
    void eventData(QVariantMap data);
    void offline(QString why);
    void note(QString text);
    void stats(QString text);
    void ended();
    void cameraEnded();
};

int main(int argc,char **argv){
    CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED);
    qputenv("QML_DISABLE_DISK_CACHE","1");
    QGuiApplication app(argc,argv);
    app.setWindowIcon(QIcon(":/remote.png"));
    app.setApplicationName("Remote");
    Tray tray;
    if(!tray.initialize())return 0;
    Bridge bridge(tray);
    AdminLink control;
    app.setApplicationVersion(REMOTE_VERSION);
    Updates updates;
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty("updates",&updates);
    engine.rootContext()->setContextProperty("hub",&bridge);
    engine.rootContext()->setContextProperty("controlApi",&control);
    engine.load(QUrl("qrc:/Main.qml"));
    if(engine.rootObjects().isEmpty())return 1;

    tray.attach(qobject_cast<QQuickWindow*>(engine.rootObjects().first()));
    return app.exec();
}
#include "main.moc"

