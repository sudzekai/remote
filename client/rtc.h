#pragma once
#include <functional>
#include <QProcess>
#include <QCoreApplication>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QUuid>
#include <QTimer>
#include <QtEndian>

// A separate local process owns ICE, DTLS-SRTP and RTP packetization. Only
// signalling goes to /room. Compressed samples use length-prefixed pipes.
class RtcTransport final : public QObject {
    QProcess *child=nullptr;
    QTimer timeout;
    QByteArray buffer;
    QString session;
    bool online=false,secured=false,deaf=false;
    void updateSecurity(QString state){
        secured=state=="ready";
        if(security)security(state);
    }
    void fail(){
        if(!child)return;
        stop();
        failed();
    }
    void control(QJsonObject msg,bool incoming){
        auto op=msg["op"].toString();
        if(!incoming&&msg.contains("secure")){
            updateSecurity(msg["secure"].toString());
            if(secured){feedback(false,true,0);feedback(true,true,0);}
            return;
        }
        if(!incoming&&(op=="voice"||op=="boxes")){
            msg["session"]=session;
            if(op=="voice"){msg["deaf"]=deaf;msg["value"]=true;}
            signalServer(msg.toVariantMap());
            return;
        }
        if(incoming&&(op=="roster"||op=="envelope")){
            if(op=="roster")updateSecurity("waiting");
            write("K"+QJsonDocument(msg).toJson(QJsonDocument::Compact));
            return;
        }
        auto state=msg["state"].toString();
        if(state=="failed"){fail();return;}
        if(state=="connected"){online=true;timeout.stop();return;}
        if(state=="disconnected"){online=false;timeout.start(18000);return;}
        if(msg.contains("kind")){
            feedback(msg["kind"].toString()=="C",msg["key"].toBool(),msg["loss"].toInt());
            return;
        }
        if(!msg.contains("sdp"))return;
        if(incoming)write("J"+QJsonDocument(msg).toJson(QJsonDocument::Compact));
        else{
            msg["op"]="rtc";msg["session"]=session;
            signalServer(msg.toVariantMap());
        }
    }
    void drain(){
        buffer+=child->readAllStandardOutput();
        int at=0;
        while(child&&buffer.size()-at>=4){
            quint32 size=qFromBigEndian<quint32>(buffer.constData()+at);
            if(!size||size>5*1024*1024){fail();return;}
            if(buffer.size()-at-4<size)break;
            auto packet=buffer.mid(at+4,size);at+=int(size)+4;
            if(packet[0]=='J')control(QJsonDocument::fromJson(packet.mid(1)).object(),false);
            else receive(packet);
        }
        if(child)buffer.remove(0,at);
    }
    void write(const QByteArray &data){
        char header[4];qToBigEndian<quint32>(quint32(data.size()),header);
        child->write(header,4);child->write(data);
    }
public:
    std::function<void(QVariantMap)> signalServer;
    std::function<void(const QByteArray&)> receive;
    std::function<void(QString)> security;
    std::function<void()> failed;
    std::function<void(bool,bool,int)> feedback;
    std::function<void(bool)> congestion;
    RtcTransport(){
        timeout.setSingleShot(true);
        connect(&timeout,&QTimer::timeout,this,[this]{fail();});
    }
    ~RtcTransport() override {stop();}
    bool start(QString room,QString user,const QByteArray &seed,const QByteArray &tag,bool muted){
        stop();
        const auto exe=QCoreApplication::applicationDirPath()+"/RemoteMedia.exe";
        if(!QFileInfo(exe).isFile())return false;
        session=QUuid::createUuid().toString(QUuid::WithoutBraces);
        child=new QProcess(this);
        child->setStandardErrorFile(QProcess::nullDevice());
        connect(child,&QProcess::bytesWritten,this,[this](qint64){
            if(child&&child->bytesToWrite()<96000&&congestion)congestion(false);
        });
        connect(child,&QProcess::readyReadStandardOutput,this,[this]{drain();});
        connect(child,&QProcess::finished,this,[this]{fail();});
        connect(child,&QProcess::errorOccurred,this,[this,token=session](QProcess::ProcessError e){
            if(token==session&&e==QProcess::FailedToStart)fail();
        },Qt::QueuedConnection);
        timeout.start(20000);
        deaf=muted;
        updateSecurity("waiting");
        child->start(exe,QStringList{});
        QJsonObject init{{"room",room},{"user",user},{"seed",QString::fromLatin1(seed.toBase64())},{"tag",QString::fromLatin1(tag.toBase64())}};
        write("I"+QJsonDocument(init).toJson(QJsonDocument::Compact));
        return true;
    }
    void stop(){
        timeout.stop();online=false;secured=false;buffer.clear();if(congestion)congestion(false);
        if(!child)return;
        auto p=child;child=nullptr;
        p->disconnect(this);p->closeWriteChannel();
        if(!p->waitForFinished(450)){p->kill();p->waitForFinished(500);}
        p->deleteLater();
    }
    bool matches(const QJsonObject &msg)const{return child&&msg["session"].toString()==session;}
    void fromServer(QJsonObject msg){
        if(matches(msg))control(msg,true);
    }
    void publish(const QByteArray &bytes){
        if(!online||!secured||bytes.isEmpty())return;
        if(bytes[0]=='V'||bytes[0]=='C'){
            if(child->bytesToWrite()>256000)feedback(bytes[0]=='C',false,32);
            // Apply backpressure before encoding the next frame, never between
            // an encoded reference frame and its dependents.
            if(child->bytesToWrite()+bytes.size()>480000&&congestion)congestion(true);
        }
        write(bytes);
    }
};
