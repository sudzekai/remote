#pragma once
#include <QQuickImageProvider>
#include <QPainter>
#include <QPainterPath>
#include <QImageReader>
#include <QCache>
#include <QMutex>
#include <QBuffer>
#include <QCryptographicHash>
#include <atomic>

// Count shared pixels until the last view releases them, even after eviction.
class Images final : public QQuickImageProvider {
    static constexpr qsizetype limit=128LL<<20;
    static inline std::atomic<qsizetype> used=0;
    static inline QMutex lock;
    QCache<QByteArray,QImage> cache{48LL<<20};
    struct Portrait {
        QByteArray encoded;
        int width,height;
        qreal radius;
        QSize bounds;
    };
    static inline QMutex sourceLock;
    static inline QCache<QByteArray,Portrait> sources{24LL<<20};

    static QImage render(const Portrait &portrait){
        const auto &[encoded,width,height,radius,bounds]=portrait;
        QBuffer source;
        source.setData(QByteArray::fromBase64(encoded));
        source.open(QIODevice::ReadOnly);
        QImageReader reader(&source,"JPEG");
        const auto size=reader.size();
        if(size.isEmpty()||size.width()>bounds.width()||size.height()>bounds.height())return {};
        if(used+qint64(size.width()*size.height()+width*height)*4>limit)return {};
        const auto image=reader.read();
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
        return retain(std::move(photo));
    }
    static void release(void *context){
        auto image=static_cast<QImage*>(context);
        used-=image->sizeInBytes();
        delete image;
    }
public:
    Images():QQuickImageProvider(Image,ForceAsynchronousImageLoading){}
    void clear(){
        QMutexLocker guard(&lock);
        cache.clear();
        QMutexLocker sourceGuard(&sourceLock);
        sources.clear();
    }
    static QString roundedUrl(const QString &data,int width,int height,qreal radius,bool banner){
        if(data.isEmpty()||data.size()>(banner?512:256)*1024||width<1||height<1||width>1200||height>600)return {};
        const auto encoded=data.toLatin1();
        const auto key="rounded-"+QCryptographicHash::hash(encoded,QCryptographicHash::Sha256).toHex()
            +"-"+QByteArray::number(width)+"-"+QByteArray::number(height)+"-"+QByteArray::number(radius)+(banner?"b":"a");
        QMutexLocker guard(&sourceLock);
        if(!sources.object(key))
            sources.insert(key,new Portrait{encoded,width,height,radius,banner?QSize(1200,600):QSize(512,512)},encoded.size());
        return "image://media/"+QString::fromLatin1(key);
    }
    static qsizetype bytes(){return used.load();}
    static QImage read(QImageReader &reader){
        QMutexLocker guard(&lock);
        const auto size=reader.scaledSize().isEmpty()?reader.size():reader.scaledSize();
        if(size.isEmpty()||qint64(size.width())*size.height()>(limit-used)/4)return {};
        return retain(reader.read());
    }
private:
    static QImage retain(QImage pixels){
        if(pixels.isNull()||used+pixels.sizeInBytes()>limit)return {};
        if(pixels.colorCount())pixels=pixels.convertToFormat(QImage::Format_ARGB32);
        if(pixels.isNull()||used+pixels.sizeInBytes()>limit)return {};
        auto owner=new QImage(std::move(pixels));
        used+=owner->sizeInBytes();
        return QImage(owner->constBits(),owner->width(),owner->height(),owner->bytesPerLine(),owner->format(),release,owner);
    }
public:
    QImage requestImage(const QString &id,QSize *size,const QSize &requested)override{
        if(id.startsWith("rounded-")){
            const auto key=id.toLatin1();
            QMutexLocker guard(&lock);
            if(auto *hit=cache.object(key)){if(size)*size=hit->size();return *hit;}
            QMutexLocker sourceGuard(&sourceLock);
            const auto *source=sources.object(key);
            if(!source)return {};
            const auto portrait=*source;
            sourceGuard.unlock();
            if(used+(6LL<<20)>limit)cache.clear();
            auto image=render(portrait);
            if(image.isNull())return {};
            if(size)*size=image.size();
            cache.insert(key,new QImage(image),image.sizeInBytes());
            return image;
        }
        const auto url=QUrl::fromEncoded(QByteArray::fromBase64(id.toLatin1(),QByteArray::Base64UrlEncoding));
        const int width=qBound(1,requested.width()>0?requested.width():2560,4096);
        const auto key=QCryptographicHash::hash(id.toLatin1(),QCryptographicHash::Sha256)+QByteArray::number(width);
        QMutexLocker guard(&lock);
        if(auto *hit=cache.object(key)){if(size)*size=hit->size();return *hit;}
        QBuffer buffer;
        QImageReader reader;
        if(url.isLocalFile())reader.setFileName(url.toLocalFile());
        else if(url.scheme()=="data"){
            auto data=url.toEncoded();
            const auto comma=data.indexOf(',');
            if(comma<0||!data.left(comma).endsWith(";base64"))return {};
            buffer.setData(QByteArray::fromBase64(data.mid(comma+1)));
            buffer.open(QIODevice::ReadOnly);reader.setDevice(&buffer);
        }else return {};
        reader.setAutoTransform(true);
        const auto original=reader.size();
        if(original.isEmpty()||qint64(original.width())*original.height()>80000000)return {};
        auto target=original.boundedTo(QSize(width,2560));
        target=original.scaled(target,Qt::KeepAspectRatio).expandedTo(QSize(1,1));
        if(target!=original)reader.setScaledSize(target);
        if(used+qint64(target.width())*target.height()*8>limit)cache.clear();
        if(used+qint64(target.width())*target.height()*4>limit)return {};
        auto image=retain(reader.read());
        if(image.isNull())return {};
        if(size)*size=image.size();
        cache.insert(key,new QImage(image),image.sizeInBytes());
        return image;
    }
};
