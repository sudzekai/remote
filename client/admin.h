#pragma once
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include "compat.h"
#include <QSslSocket>
#include <QHostAddress>
#include <QJsonDocument>
#include <QJsonObject>
#include <QTimer>
#include <QUrl>

class AdminLink final:public QObject {
    Q_OBJECT
    QSslSocket *channel=nullptr;
    QTimer heartbeat,limit;
    QByteArray input,auth;
    bool upgraded=false,authorized=false;
    void read(){
        input+=channel->readAll();
        if(input.size()>8*1024*1024){stop("Слишком большой ответ API");return;}
        if(!upgraded){
            int end=input.indexOf("\r\n\r\n");
            if(end<0)return;
            if(input.startsWith("HTTP/1.1 101 ")||input.startsWith("HTTP/1.1 409 ")){
                const auto problem=versionError(input.first(end));
                if(!problem.isEmpty()){stop(problem);return;}
            }
            if(!input.startsWith("HTTP/1.1 101 ")){stop("API отклонил подключение");return;}
            upgraded=true;input.remove(0,end+4);channel->write(auth);auth.fill(0);auth.clear();
        }
        while(channel){
            int end=input.indexOf('\n');if(end<0)return;
            auto msg=QJsonDocument::fromJson(input.first(end)).object();input.remove(0,end+1);
            if(msg["op"]=="error"){stop(msg["text"].toString());return;}
            limit.start(45000);
            if(msg["op"]=="pong")continue;
            if(authorized&&msg["op"]=="diagnostics"){emit diagnostics(msg.toVariantMap());continue;}
            if(msg["op"]!="catalog"){stop("Нужен API с поддержкой Remote Admin");return;}
            authorized=true;heartbeat.start(15000);emit catalog(msg.toVariantMap());
        }
    }
    void stop(QString reason){
        heartbeat.stop();limit.stop();
        if(channel){auto old=channel;channel=nullptr;old->disconnect(this);old->abort();old->deleteLater();}
        auth.fill(0);auth.clear();input.clear();upgraded=false;authorized=false;
        emit ended(reason);
    }
public:
    AdminLink(){
        connect(&heartbeat,&QTimer::timeout,this,[this]{send({{"op","ping"}});});
        connect(&limit,&QTimer::timeout,this,[this]{stop("API не отвечает");});
    }
    Q_INVOKABLE void logout(){stop({});}
    Q_INVOKABLE void login(QString address,QString tls,QString login,QString password){
        if(channel)stop({});
        QUrl u("https://"+address.trimmed());
        QString host=QHostAddress(u.host()).isNull()?u.host():tls.trimmed();
        if(host.isEmpty())host=u.host();
        if(!u.isValid()||host.isEmpty()||!u.path().isEmpty()||!u.userInfo().isEmpty()||u.hasQuery()||u.hasFragment()||
           u.port(443)<1||host.contains('\r')||host.contains('\n')){stop("Проверьте адрес API");return;}
        auth=QJsonDocument(QJsonObject{{"op","adminLogin"},{"login",login.trimmed()},{"password",password}}).toJson(QJsonDocument::Compact)+'\n';
        channel=new QSslSocket(this);
        connect(channel,&QSslSocket::encrypted,this,[this,host]{
            channel->write("GET /room HTTP/1.1\r\nHost: "+host.toUtf8()+"\r\nConnection: Upgrade\r\nUpgrade: remote-v1\r\nX-Remote-Version: " REMOTE_VERSION "\r\n\r\n");
        });
        connect(channel,&QSslSocket::readyRead,this,&AdminLink::read);
        connect(channel,&QSslSocket::errorOccurred,this,[this](auto){if(channel)stop(channel->errorString());});
        limit.start(15000);
        channel->connectToHostEncrypted(u.host(),u.port(443),host);
    }
    Q_INVOKABLE void send(QVariantMap data){
        if(channel&&authorized)channel->write(QJsonDocument::fromVariant(data).toJson(QJsonDocument::Compact)+'\n');
    }
signals:
    void ended(QString reason);
    void catalog(QVariantMap result);
    void diagnostics(QVariantMap result);
};
