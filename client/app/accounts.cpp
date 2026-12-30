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
    return !login.isEmpty()&&accounts.contains(accountKey(address,tls,login,room));
}

void Bridge::forget(QString address,QString tls,QString login,QString room) {
    accounts.remove(accountKey(address,tls,login,room));accounts.sync();
}

void Bridge::save(QVariantList servers) {
    auto json = QJsonDocument::fromVariant(servers).toJson(QJsonDocument::Compact);
    settings.setValue("servers",QString::fromUtf8(json));
    settings.sync();
}

void Bridge::passwordChange(QString id,QString old,QString password) {
    nextPassword.clear();
    if(id==user&&rememberAccount)nextPassword=protect(password.toUtf8(),currentKey,true);
    send({{"op","password"},{"target",id},{"password",password},{"text",old}});
}

void Bridge::acceptSession(QJsonObject &obj) {
    user=obj["id"].toString();
    auto scope=host+":"+QString::number(portNumber);
    auto sid=obj["serverId"].toString();
    if(!sid.isEmpty()&&sid!="legacy")scope+="/"+sid;
    cacheScope=scope+"/"+user; audio.identity(scope,user);
    const auto previousKey=pendingKey;
    auto scoped=accountKey(loginAddress,loginTls,loginName,ClientRules::accountScope(sid,obj["name"].toString()));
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
