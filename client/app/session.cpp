#include "rules.h"
#include "bridge.h"
#include <QHostAddress>
#include "compat.h"

void Bridge::read() {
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
        if(op=="welcome")fileToken=obj.take("fileToken").toString();
        if(obj.contains("storage"))fileLimit=qint64(obj["storage"].toObject()["MaxMB"].toInt(100))<<20;
        if(op=="error"){closeRoom(obj["text"].toString());return;}
        deadline.start(45000);
        if(op=="serverInfo"){closeRoom("");emit eventData(obj.toVariantMap());return;}
        if(op=="welcome")acceptSession(obj);
        if(op=="profileResult"&&obj["action"]=="password"){
            if(!nextPassword.isEmpty()&&obj["ok"].toBool()){accounts.setValue(currentKey,nextPassword);accounts.sync();}
            nextPassword.clear();
        }
        if(op=="pong"&&pingTime.isValid()){emit latency(int(pingTime.elapsed()));pingTime.invalidate();}
        if(op=="rtc"){rtc.fromServer(obj);continue;}
        if(op=="demand"){
            video.audience(obj["screen"].toBool());webcam.audience(obj["camera"].toBool());continue;
        }
        if(op=="people")updateMedia(obj);
        if(op!="pong")emit eventData(obj.toVariantMap());
    }
}

void Bridge::closeRoom(QString why) {
    keepAwake(false);
    cancelPreviews();posters.clear();cacheScope.clear();pendingKey.clear();protectedPassword.clear();resetTransfers();
    nextPassword.clear();currentKey.clear();joined=false;rtc.stop();preview.leave();audio.leave();video.stop();webcam.stop();remoteVideo.clear();streams.clear();user.clear();
    if(socket){auto s=socket;socket=nullptr;s->disconnect(this);s->abort();s->deleteLater();}
    heartbeat.stop();deadline.stop();input.clear();auth.clear();upgraded=false;
    emit offline(why);
}

void Bridge::login(QString address,QString tls,QVariantMap credentials,bool remember) {
    closeRoom("");
    QUrl u("https://"+address.trimmed());
    if(!u.isValid()||u.host().isEmpty()||!u.path().isEmpty()||!u.userInfo().isEmpty()||u.hasQuery()||u.hasFragment()||u.port(443)<1){emit offline("Проверьте адрес и порт");return;}
    host=QHostAddress(u.host()).isNull()?u.host():tls.trimmed();
    if(host.isEmpty())host=u.host();
    if(host.contains('\r')||host.contains('\n')){emit offline("Проверьте имя TLS");return;}
    loginAddress=address;loginTls=tls;loginName=credentials.value("login").toString();
    auto sid=credentials.value("serverId").toString();
    pendingKey=accountKey(address,tls,loginName,ClientRules::accountScope(sid,credentials.value("server").toString()));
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

void Bridge::openSocket(QString destination,int port) {
    socket=new QSslSocket(this);
    connect(socket,&QSslSocket::readyRead,this,&Bridge::read);
    connect(socket,&QSslSocket::encrypted,this,[this]{
        socket->write("GET /room HTTP/1.1\r\nHost: "+host.toUtf8()+"\r\nConnection: Upgrade\r\nUpgrade: remote-v1\r\nX-Remote-Version: " REMOTE_VERSION "\r\n\r\n");
    });
    connect(socket,&QSslSocket::errorOccurred,this,[this](auto){if(socket)closeRoom(socket->errorString());});
    deadline.start(15000);
    socket->connectToHostEncrypted(destination,port,host);
}

void Bridge::send(QVariantMap data) {
    if(socket&&upgraded)socket->write(QJsonDocument::fromVariant(data).toJson(QJsonDocument::Compact)+'\n');
}
