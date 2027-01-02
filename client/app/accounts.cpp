#include "rules.h"
#include "bridge.h"
#include <dpapi.h>

QString Bridge::accountKey(QString address,QString tls,QString login,QString room) {
    QJsonArray tuple{address.trimmed().toLower(),tls.trimmed().toLower(),login.trimmed().toLower()};
    if(!room.trimmed().isEmpty())tuple.append(room.trimmed().toLower());
    return "login/"+QString::fromLatin1(QJsonDocument(tuple).toJson(QJsonDocument::Compact).toHex());
}

QByteArray Bridge::protect(QByteArray data,const QString &key,bool encrypt) {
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

QVariantList Bridge::saved() const {
    const auto json = settings.value("servers").toString().toUtf8();
    auto servers = QJsonDocument::fromJson(json).array().toVariantList();
    for (auto &item : servers) {
        auto row = item.toMap();
        if (row.value("sid").toString().isEmpty()) {
            const auto room = row.value("room").toString();
            row["name"] = room.isEmpty() ? row.value("addr") : room;
            item = row;
        }
    }
    return servers;
}

bool Bridge::stored(QString address,QString tls,QString login,QString room) {
    const auto key=accountKey(address,tls,login,room);
    return !login.isEmpty()&&accounts.contains("tokens/"+key);
}

void Bridge::forget(QString address,QString tls,QString login,QString room) {
    const auto key=accountKey(address,tls,login,room);
    accounts.remove("tokens/"+key);accounts.sync();
}

void Bridge::save(QVariantList servers) {
    auto json = QJsonDocument::fromVariant(servers).toJson(QJsonDocument::Compact);
    settings.setValue("servers",QString::fromUtf8(json));
    settings.sync();
}

static QString draftKey(const QString &address,const QString &tls,const QString &uid,const QString &server){
    QJsonArray tuple{address.toLower(),tls.toLower(),uid,server};
    return "drafts/"+QString::fromLatin1(QCryptographicHash::hash(QJsonDocument(tuple).toJson(QJsonDocument::Compact),QCryptographicHash::Sha256).toHex());
}

QVariantMap Bridge::loadDraft(QString uid,QString server){
    const auto key=draftKey(loginAddress,loginTls,uid,server);
    return QJsonDocument::fromJson(protect(accounts.value(key).toByteArray(),key,false)).object().toVariantMap();
}

void Bridge::storeDraft(QString uid,QString server,QString text,QString reply){
    if(uid.isEmpty()||server.isEmpty())return;
    const auto key=draftKey(loginAddress,loginTls,uid,server);
    if(text.isEmpty()&&reply.isEmpty()){accounts.remove(key);accounts.sync();return;}
    QJsonObject data{{"text",text},{"reply",reply}};
    const auto sealed=protect(QJsonDocument(data).toJson(QJsonDocument::Compact),key,true);
    if(!sealed.isEmpty())accounts.setValue(key,sealed);
    else emit note("Не удалось сохранить черновик");
}

void Bridge::passwordChange(QString id,QString old,QString password) {
    send({{"op","password"},{"target",id},{"password",password},{"text",old}});
}

void Bridge::acceptSession(QJsonObject &obj) {
    user=obj["id"].toString();
    auto scope=host+":"+QString::number(portNumber);
    auto sid=obj["serverId"].toString();
    if(!sid.isEmpty()&&sid!="legacy")scope+="/"+sid;
    cacheScope=scope+"/"+user+"/"+obj["uid"].toString(); audio.identity(scope,user);
    roomId=sid;
    currentKey=accountKey(loginAddress,loginTls,loginName,ClientRules::accountScope(sid,obj["name"].toString()));
    auto pair=obj.take("tokens").toObject();
    obj["remembered"]=tokens(pair);
    if(!pendingKey.isEmpty()&&!pair.isEmpty()){
        if(pendingKey!=currentKey)accounts.remove("tokens/"+pendingKey);
        accounts.sync();
    }
    pendingKey.clear();
    obj["restored"]=restoring;
    if(!restoring)restoreQueue();
    restoring=false;attempts=0;
    pump(false);pump(true);
}

bool Bridge::tokens(QJsonObject pair){
    if(pair.isEmpty())return false;
    accessToken=pair["access"].toString();
    if(pair.contains("refresh"))refreshToken=pair["refresh"].toString();
    if(accessToken.isEmpty()||refreshToken.isEmpty())return false;
    renew.start(1000*qBound(1,pair["lifetime"].toInt()-90,510));
    const auto key="tokens/"+currentKey;
    if(!rememberAccount){accounts.remove(key);accounts.sync();return false;}
    auto sealed=protect(refreshToken.toUtf8(),key,true);
    if(sealed.isEmpty()){accounts.remove(key);accounts.sync();return false;}
    accounts.setValue(key,sealed);accounts.sync();
    return accounts.status()==QSettings::NoError;
}
