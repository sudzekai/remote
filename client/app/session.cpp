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
        if(!input.startsWith("HTTP/1.1 101 ")){interrupted("Сервер отклонил подключение");return;}
        input.remove(0,end+4);upgraded=true;
        socket->write(auth);auth.fill(0);auth.clear();heartbeat.start(5000);
    }
    while(socket){
        int end=input.indexOf('\n');if(end<0)break;
        auto line=input.first(end);input.remove(0,end+1);
        if(!line.startsWith('{'))continue;
        auto obj=QJsonDocument::fromJson(line).object();
        auto op=obj["op"].toString();
        if(obj.contains("storage")){
            const auto room=obj.value("serverId").toString();
            const auto mb=obj.value("storage").toObject().value("MaxMB").toInt();
            if(!room.isEmpty()&&mb>0&&mb<=1024)transfers.limits[room]=qint64(mb)<<20;
        }
        if(op=="error"){
            if(obj["expired"].toBool()&&!refreshToken.isEmpty()){
                accounts.remove("tokens/"+(currentKey.isEmpty()?pendingKey:currentKey));accounts.sync();
            }
            closeRoom(obj["text"].toString());return;
        }
        if(op=="tokens"){tokens(obj.take("tokens").toObject());continue;}
        if(op=="signedOut"||(op=="profileResult"&&obj["action"]=="password"&&obj["ok"].toBool())){
            forget(loginAddress,loginTls,loginName,ClientRules::accountScope(roomId,{}));
            closeRoom(op=="signedOut"?"":"Пароль изменён. Войдите снова.");return;
        }
        if(op=="profileResult"&&obj["action"]=="logout"){signingOut=false;emit note(obj["text"].toString());}
        if(!signingOut)deadline.start(45000);
        if(op=="serverInfo"){closeRoom("");emit eventData(obj.toVariantMap());return;}
        if(op=="welcome")acceptSession(obj);
        if(op=="pong"&&pingTime.isValid()){emit latency(int(pingTime.elapsed()));pingTime.invalidate();}
        if(op=="roster"&&rtc.matches(obj)&&!checkDevices(obj["members"].toObject())){
            join(false,false);
            emit eventData({{"op","voiceDenied"},{"text","Ключ известной сессии изменился. Звонок остановлен."}});
            continue;
        }
        if(op=="rtc"||op=="roster"||op=="envelope"){rtc.fromServer(obj);continue;}
        if(op=="demand"){
            video.audience(obj["screen"].toBool());webcam.audience(obj["camera"].toBool());continue;
        }
        if(op=="snapshot"){viewId=obj.value("serverId").toString();changed();}
        if(op=="people"&&obj.value("serverId").toString()==(joined?callId:viewId))updateMedia(obj);
        if(op!="pong")emit eventData(obj.toVariantMap());
    }
}

void Bridge::releaseConnection(){
    if(socket){auto s=socket;socket=nullptr;s->disconnect(this);s->abort();s->deleteLater();}
    heartbeat.stop();deadline.stop();renew.stop();retry.stop();
    input.clear();auth.fill(0);auth.clear();upgraded=false;
    keepAwake(false);cancelPreviews();joined=false;
    rtc.stop();preview.leave();audio.leave();video.stop();webcam.stop();
    remoteVideo.clear();streams.clear();
}

void Bridge::closeRoom(QString why) {
    releaseConnection();
    posters.clear();cacheScope.clear();pendingKey.clear();resetTransfers();
    currentKey.clear();roomId.clear();viewId.clear();callId.clear();pendingDevices.clear();refreshToken.clear();user.clear();
    attempts=0;restoring=false;signingOut=false;
    emit offline(why);
}

void Bridge::logout(){
    if(refreshToken.isEmpty()){forget(loginAddress,loginTls,loginName,ClientRules::accountScope(roomId,{}));closeRoom("");return;}
    if(!socket||!upgraded||restoring||signingOut)return;
    signingOut=true;
    renew.stop();send({{"op","logout"}});deadline.start(8000);
}

void Bridge::recoverMedia(){
    if(joined&&!restoring)interrupted("Потеряно соединение WebRTC");
}

void Bridge::interrupted(QString reason){
    if(signingOut){
        forget(loginAddress,loginTls,loginName,ClientRules::accountScope(roomId,{}));
        closeRoom("Выход на сервере не подтверждён. Проверьте сессии после входа.");return;
    }
    if(refreshToken.isEmpty()||roomId.isEmpty()||user.isEmpty()){closeRoom(reason);return;}
    restoring=true;
    const int delay=qMin(30,1<<qMin(attempts,5));
    ++attempts;
    emit reconnecting(attempts,delay);
    releaseConnection();pauseTransfers();
    retry.start(1000*delay);
}

void Bridge::resumeSession(){
    if(!restoring)return;
    QVariantMap request{{"op","resume"},{"login",loginName},{"serverId",roomId},{"automatic",true},
                        {"access",accessToken},{"refresh",refreshToken}};
    auth=QJsonDocument::fromVariant(request).toJson(QJsonDocument::Compact)+'\n';
    openSocket(QUrl("https://"+loginAddress).host(),portNumber);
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
    if(credentials.value("op")=="lookup")pendingKey.clear();
    else if(credentials.value("password").toString().isEmpty()){
        if(credentials.value("op")!="login"){closeRoom("Введите пароль");return;}
        const auto key="tokens/"+pendingKey;
        auto plain=protect(accounts.value(key).toByteArray(),key,false);
        if(plain.isEmpty()){closeRoom("Сессия недоступна. Введите пароль.");return;}
        refreshToken=QString::fromUtf8(plain);
        plain.fill(0);
        credentials["op"]="resume";credentials["refresh"]=refreshToken;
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
    connect(socket,&QSslSocket::disconnected,this,[this]{if(socket)interrupted("Соединение прервано");});
    connect(socket,&QSslSocket::errorOccurred,this,[this](auto){if(socket)interrupted(socket->errorString());});
    deadline.start(15000);
    socket->connectToHostEncrypted(destination,port,host);
}

void Bridge::send(QVariantMap data) {
    const auto op=data.value("op").toString();
    static const QStringList media={"voice","deaf","mute","camera","share","rtc","boxes","watch","stillDone"};
    if(!data.contains("serverId"))data.insert("serverId",media.contains(op)?callId:viewId);
    if(socket&&upgraded&&!restoring)socket->write(QJsonDocument::fromVariant(data).toJson(QJsonDocument::Compact)+'\n');
}
