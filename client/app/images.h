#pragma once
#include <QQuickImageProvider>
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
    static void release(void *context){
        auto image=static_cast<QImage*>(context);
        used-=image->sizeInBytes();
        delete image;
    }
public:
    Images():QQuickImageProvider(Image,ForceAsynchronousImageLoading){}
    void clear(){QMutexLocker guard(&lock);cache.clear();}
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
