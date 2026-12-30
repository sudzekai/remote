#pragma once
#include <QBuffer>
#include <QImage>
#include <QMediaPlayer>
#include <QTimer>
#include <QVideoSink>
#include <QVideoFrame>
#include <QQueue>
#include <QCache>
#include <functional>

// One silent decoder for cached files. Never bind it to the viewer's audio output.
class Posters : public QObject {
    QQueue<QPair<QString,QUrl>> pending;
    QMediaPlayer *current=nullptr;
    QCache<QString,QString> cache{8192}; // KiB, least recently used first
    QString active;
    QTimer timeout;
    std::function<void(QString,QString)> ready;

    void next(){
        if(current||pending.isEmpty())return;
        const auto [id,url]=pending.dequeue();
        active=id;
        auto *player=current=new QMediaPlayer(this);
        auto *sink=new QVideoSink(player);
        player->setVideoSink(sink);
        connect(sink,&QVideoSink::videoFrameChanged,this,[this,player,id](const QVideoFrame &frame){
            if(player!=current||!frame.isValid())return;
            const auto image=frame.toImage().scaled(520,360,Qt::KeepAspectRatio,Qt::SmoothTransformation);
            QByteArray jpeg;QBuffer buf(&jpeg);buf.open(QIODevice::WriteOnly);
            if(!image.isNull()&&image.save(&buf,"JPEG",80)){
                auto uri="data:image/jpeg;base64,"+QString::fromLatin1(jpeg.toBase64());
                cache.insert(id,new QString(uri),qMax<qsizetype>(128,(uri.size()*2+1023)/1024));
                ready(id,uri);
            }
            if(player==current)finish();
        },Qt::QueuedConnection);
        connect(player,&QMediaPlayer::mediaStatusChanged,this,[this,player](QMediaPlayer::MediaStatus status){
            if(player!=current)return;
            if(status==QMediaPlayer::InvalidMedia){finish();return;}
            if(status==QMediaPlayer::LoadedMedia){
                if(!player->hasVideo()){finish();return;}
                player->setPosition(qMin<qint64>(1000,player->duration()/5));
                player->pause();
            }
        },Qt::QueuedConnection);
        timeout.start(8000);
        player->setSource(url);
    }
    void finish(){
        timeout.stop();active.clear();
        if(current){current->deleteLater();current=nullptr;}
        if(!pending.isEmpty())QTimer::singleShot(0,this,[this]{next();});
    }
public:
    explicit Posters(std::function<void(QString,QString)> callback):ready(std::move(callback)){
        timeout.setSingleShot(true);
        connect(&timeout,&QTimer::timeout,this,[this]{finish();});
    }
    void clear(){pending.clear();cache.clear();finish();}
    QString get(const QString &id,const QUrl &url){
        if(auto *value=cache.object(id))return *value;
        add(id,url);return {};
    }
    void add(const QString &id,const QUrl &url){
        if(id.isEmpty()||!url.isLocalFile()||active==id||cache.contains(id))return;
        for(const auto &pair:pending)if(pair.first==id)return;
        if(pending.size()>=64)pending.dequeue();
        pending.enqueue(qMakePair(id,url));next();
    }
};
