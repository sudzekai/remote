#pragma once
#include "capture.h"
#include <QVideoSink>
#include <QCamera>
#include <QCameraDevice>
#include <QMediaDevices>
#include <QMediaCaptureSession>
#include <QVideoFrame>
#include <QGuiApplication>
#include <QScreen>
#include <QPointer>
#include <QThreadPool>
#include <mutex>
#include <QElapsedTimer>
#include <libyuv.h>
#include <wels/codec_api.h>

struct Codec {
    ISVCEncoder *enc=nullptr;
    ISVCDecoder *dec=nullptr;
    int w=0,h=0,lastRate=0,lastFPS=0;
    QByteArray planes;
    void reset(){
        if(enc){enc->Uninitialize();WelsDestroySVCEncoder(enc);enc=nullptr;}
        if(dec){dec->Uninitialize();WelsDestroyDecoder(dec);dec=nullptr;}
    }
    ~Codec(){reset();}
    bool setup(int width,int height,int fps,int rate){
        reset();
        w=width;h=height;lastRate=rate;lastFPS=fps;
        if(WelsCreateSVCEncoder(&enc)!=0||!enc)return false;
        SEncParamExt params{};
        enc->GetDefaultParams(&params);
        params.iUsageType=CAMERA_VIDEO_REAL_TIME;
        params.iPicWidth=w;params.iPicHeight=h;params.fMaxFrameRate=float(fps);
        params.iRCMode=RC_BITRATE_MODE;params.iTargetBitrate=rate;
        params.iSpatialLayerNum=1;params.iTemporalLayerNum=1;
        params.bEnableFrameSkip=true;params.uiIntraPeriod=std::max(3,(fps+1)/2);
        params.iMultipleThreadIdc=4;params.iComplexityMode=LOW_COMPLEXITY;
        auto &layer=params.sSpatialLayers[0];
        layer.iVideoWidth=w;layer.iVideoHeight=h;layer.fFrameRate=float(fps);
        layer.iSpatialBitrate=rate;layer.iMaxSpatialBitrate=rate;
        if(w>=640&&h>=360){
            layer.sSliceArgument.uiSliceMode=SM_FIXEDSLCNUM_SLICE;
            layer.sSliceArgument.uiSliceNum=4;
        }else params.iMultipleThreadIdc=1;
        planes.resize(w*h*3/2);
        return enc->InitializeExt(&params)==0;
    }
    QByteArray encode(QImage image,int height,int fps,int rate,qint64 timestamp){
        if(image.isNull())return {};
        auto bounds=QSize(height*16/9,height);
        auto size=image.size();
        if(size.width()>bounds.width()||size.height()>height)size.scale(bounds,Qt::KeepAspectRatio);
        int width=size.width()&~1;int rows=size.height()&~1;
        if(width<32||rows<32)return {};
        if(enc&&w==width&&h==rows&&fps==lastFPS&&rate!=lastRate){
            SBitrateInfo target{SPATIAL_LAYER_ALL,rate};
            int first=rate>lastRate?ENCODER_OPTION_MAX_BITRATE:ENCODER_OPTION_BITRATE;
            int second=rate>lastRate?ENCODER_OPTION_BITRATE:ENCODER_OPTION_MAX_BITRATE;
            if(enc->SetOption(ENCODER_OPTION(first),&target)==0&&enc->SetOption(ENCODER_OPTION(second),&target)==0)
                lastRate=rate;
        }
        if((!enc||w!=width||h!=rows||fps!=lastFPS||rate!=lastRate)&&!setup(width,rows,fps,rate))return "error";
        if(image.size()!=QSize(w,h))image=image.scaled(w,h,Qt::IgnoreAspectRatio,Qt::FastTransformation);
        if(image.format()!=QImage::Format_RGB32&&image.format()!=QImage::Format_ARGB32&&image.format()!=QImage::Format_ARGB32_Premultiplied)
            image=image.convertToFormat(QImage::Format_RGB32);
        SSourcePicture pic{};pic.iColorFormat=videoFormatI420;pic.iPicWidth=w;pic.iPicHeight=h;
        pic.uiTimeStamp=timestamp;pic.iStride[0]=w;pic.iStride[1]=pic.iStride[2]=w/2;
        pic.pData[0]=reinterpret_cast<unsigned char*>(planes.data());
        pic.pData[1]=pic.pData[0]+w*h;pic.pData[2]=pic.pData[1]+w*h/4;
        libyuv::ARGBToI420(image.constBits(),image.bytesPerLine(),pic.pData[0],w,pic.pData[1],w/2,pic.pData[2],w/2,w,h);
        SFrameBSInfo bs{};
        if(enc->EncodeFrame(&pic,&bs)!=0)return "error";
        if(bs.eFrameType==videoFrameTypeSkip)return {};
        QByteArray payload;
        for(int i=0;i<bs.iLayerNum;i++){
            const auto &l=bs.sLayerInfo[i];int n=0;
            for(int j=0;j<l.iNalCount;j++)n+=l.pNalLengthInByte[j];
            payload.append(reinterpret_cast<const char*>(l.pBsBuf),n);
        }
        return QByteArray("V")+payload;
    }
    QVideoFrame decode(const QByteArray &packet){
        if(!dec){
            if(WelsCreateDecoder(&dec)!=0||!dec)return {};
            SDecodingParam p{};p.sVideoProperty.eVideoBsType=VIDEO_BITSTREAM_AVC;
            if(dec->Initialize(&p)!=0){reset();return {};}
        }
        auto data=packet.mid(1);
        if(data.isEmpty())return {};
        SBufferInfo info{};unsigned char *buffers[3]{};
        dec->DecodeFrameNoDelay(reinterpret_cast<const unsigned char*>(data.constData()),data.size(),buffers,&info);
        if(info.iBufferStatus!=1)return {};
        auto &s=info.UsrData.sSystemBuffer;
        if(s.iWidth<1||s.iHeight<1||s.iWidth>2560||s.iHeight>1440)return {};
        // libyuv ARGBToI420 uses the limited-range BT.601 matrix at every resolution.
        QVideoFrameFormat format({s.iWidth,s.iHeight},QVideoFrameFormat::Format_YUV420P);
        format.setColorSpace(QVideoFrameFormat::ColorSpace_BT601);
        format.setColorRange(QVideoFrameFormat::ColorRange_Video);
        format.setColorTransfer(QVideoFrameFormat::ColorTransfer_BT601);
        QVideoFrame frame(format);
        if(!frame.map(QVideoFrame::WriteOnly))return {};
        for(int i=0;i<3;i++)libyuv::CopyPlane(buffers[i],s.iStride[i!=0],frame.bits(i),frame.bytesPerLine(i),s.iWidth>>(i?1:0),s.iHeight>>(i?1:0));
        frame.unmap();return frame;
    }
};

// Decode every dependent frame in order, but wake the GUI only once per batch.
class VideoFrames {
    std::mutex mutex;
public:
    struct Batch {QVideoFrame frame;int completed=0;};
    bool push(QVideoFrame frame){
        std::lock_guard guard(mutex);
        if(frame.isValid())batch.frame=std::move(frame);
        return ++batch.completed==1;
    }
    Batch take(){
        std::lock_guard guard(mutex);
        return std::exchange(batch,Batch{});
    }
private:
    Batch batch;
};

class Video: public QObject {
    Q_OBJECT
    Capture capture;
    std::unique_ptr<QCamera> camera;
    std::unique_ptr<QMediaCaptureSession> session;
    QVideoSink framesIn;
    qint64 cameraTime=-1000;
    QPointer<QVideoSink> sink;
    QThreadPool pool;
    Codec codec;
    std::shared_ptr<VideoFrames> ready=std::make_shared<VideoFrames>();
    int revision=0,queued=0,height=1080,fps=60,frames=0;
    qint64 mark=0;
    bool recovering=false;
    QElapsedTimer clock;
public:
    std::function<void(QImage)> thumbnail;
    void sample(const QVideoFrame &frame){
        if(!thumbnail||!frame.isValid())return;
        auto f=std::move(thumbnail);thumbnail={};f(frame.toImage());
    }
    bool sharing=false;
    std::atomic<int> maxHeight{1440},maxFPS{60},maxRate{20000000},targetRate{4000000};
    std::atomic<bool> wanted{false},forceKey{false},congested{false};
    qint64 lastSlow=-3000,lastIncrease=0;
    void audience(bool value){
        if(value&&!wanted)forceKey=true;
        wanted=value;
    }
    void feedback(bool key,int loss){
        if(!sharing||!wanted)return;
        if(key){forceKey=true;return;}
        const auto now=clock.elapsed();
        const int cap=std::min(maxRate.load(),camera?2500000:20000000);
        const int current=std::min(cap,targetRate.load());
        if(loss>=6&&now-lastSlow>=1200){
            targetRate=std::max(250000,current*(loss>=24?65:82)/100);
            lastSlow=now;
        }else if(loss<3&&now-lastSlow>=4500&&now-lastIncrease>=2200){
            targetRate=std::min(cap,current+std::max(180000,current/8));
            lastIncrease=now;
        }
    }
    QByteArray compress(const QImage &frame,int h,int fr,int ceiling,qint64 now){
        if(!wanted||congested)return {};
        if(forceKey.exchange(false)&&codec.enc)codec.enc->ForceIntraFrame(true);
        const auto bitrate=std::min({ceiling,maxRate.load(),targetRate.load(),20000000});
        return codec.encode(frame,std::min(h,maxHeight.load()),std::min(fr,maxFPS.load()),bitrate,now);
    }
    Video(){pool.setMaxThreadCount(1);}
    ~Video(){stop();pool.waitForDone();}
    QElapsedTimer stillAge;
    bool idle()const{return !sink&&(!thumbnail||stillAge.hasExpired(10000));}
    void output(QVideoSink *s){sink=s;}
    void detach(QVideoSink *s){if(sink==s)sink=nullptr;}
    QVariantList sources(){return capture.sources();}
    std::function<QImage()> preview(int index){return capture.preview(index);}
    unsigned long soundProcess(int index)const{return capture.soundProcess(index);}
    bool start(int index,int rows,int fr){
        stop();height=std::clamp(rows,240,1440);fps=std::clamp(fr,5,60);
        targetRate=std::min(maxRate.load(),height>=1080?6000000:3000000);
        clock.start();mark=frames=0;
        struct Pending {
            std::atomic_bool preview{};
            std::atomic_int outgoing{};
            std::mutex lock;
            bool encoding=false;
            QImage latest;
            qint64 timestamp=0;
        };
        auto pending=std::make_shared<Pending>();
        sharing=capture.start(index,fr,[this,pending,seq=revision,h=height,fr,previous=qint64(-1000)](QImage frame) mutable {
            const auto now=clock.elapsed();
            const int limit=maxFPS.load();
            if(limit<fr&&now-previous<1000/std::max(limit,1)-2)return;
            previous=now;
            // Presentation never waits for the encoder. Bound outstanding work
            // separately so a busy UI cannot build up a queue of raw frames.
            if(!pending->preview.exchange(true)){
                QMetaObject::invokeMethod(this,[this,pending,seq,frame]{
                    pending->preview=false;
                    if(seq!=revision)return;
                    if(thumbnail){auto cb=std::move(thumbnail);thumbnail={};cb(frame);}
                    if(sink)sink->setVideoFrame(QVideoFrame(frame));
                },Qt::QueuedConnection);
            }
            if(!wanted||congested)return;
            {
                std::lock_guard lock(pending->lock);
                pending->latest=std::move(frame);
                pending->timestamp=now;
                if(pending->encoding)return;
                pending->encoding=true;
            }
            pool.start([this,seq,h,fr,pending]{
              for(;;){
                QImage current;
                qint64 now;
                {
                    std::lock_guard lock(pending->lock);
                    if(pending->latest.isNull()){pending->encoding=false;return;}
                    current.swap(pending->latest);
                    now=pending->timestamp;
                }
                if(pending->outgoing>=2)continue;
                auto data=compress(current,h,fr,20000000,now);
                ++pending->outgoing;
                QMetaObject::invokeMethod(this,[this,seq,data,now,w=codec.w,rows=codec.h,pending]{
                    --pending->outgoing;
                    if(seq!=revision)return;
                    if(data=="error"){emit failed("Ошибка кодирования H.264");return;}
                    if(!data.isEmpty()){emit packet(data);++frames;}
                    if(now-mark>=1000){emit stats(QString("%1 × %2   ·   %3 FPS").arg(w).arg(rows).arg(qRound(frames*1000./(now-mark))));mark=now;frames=0;}
                });
              }
            });
        },[this,seq=revision](QString error){
            QMetaObject::invokeMethod(this,[this,seq,error]{if(seq==revision)emit failed(error);},Qt::QueuedConnection);
        });
        return sharing;
    }
    bool webcam(QCameraDevice device){
        stop();
        if(device.isNull())return false;
        session=std::make_unique<QMediaCaptureSession>();
        camera=std::make_unique<QCamera>(device);
        QCameraFormat best;
        int score=-1;
        for(auto f:device.videoFormats()){
            auto s=f.resolution();int area=s.width()*s.height();
            if(s.width()<=1280&&s.height()<=720&&f.maxFrameRate()>=24&&area>score){best=f;score=area;}
        }
        if(score>0)camera->setCameraFormat(best);
        session->setCamera(camera.get());session->setVideoSink(&framesIn);
        clock.restart();cameraTime=-1000;sharing=true;
        connect(camera.get(),&QCamera::errorOccurred,this,[this,seq=revision](QCamera::Error,QString text){
            if(seq==revision)emit failed(text.isEmpty()?"Камера недоступна":text);
        },Qt::QueuedConnection);
        connect(&framesIn,&QVideoSink::videoFrameChanged,camera.get(),[this,seq=revision](const QVideoFrame &f){
            auto now=clock.elapsed();
            if(!f.isValid()||seq!=revision||now-cameraTime<1000/std::min(30,maxFPS.load())-1||queued>=2)return;
            cameraTime=now;
            auto frame=f.toImage();
            if(frame.isNull())return;
            if(sink)sink->setVideoFrame(QVideoFrame(frame));
            ++queued;
            pool.start([this,frame,now,seq]{
                auto data=compress(frame,720,30,2500000,now);
                QMetaObject::invokeMethod(this,[this,seq,data]() mutable {
                    if(seq!=revision)return;
                    --queued;
                    if(data=="error"){emit failed("Ошибка кодирования камеры");return;}
                    if(!data.isEmpty()){data[0]='C';emit packet(data);}
                });
            });
        });
        camera->start();
        return true;
    }
    void stop(){
        wanted=false;targetRate=2000000;lastSlow=-3000;lastIncrease=0;thumbnail={};sharing=false;++revision;
        if(camera){camera->stop();session.reset();camera.reset();}
        ready=std::make_shared<VideoFrames>();
        queued=0;recovering=false;congested=false;capture.stop();
        pool.clear();pool.start([this]{codec.reset();});
        if(sink)sink->setVideoFrame({});
    }
    void receive(QByteArray data){
        if(sharing||data.size()<4)return;
        // Don't discard arbitrary P-frames. On sustained overload discard
        // the broken chain until an Annex B IDR arrives.
        if(queued>=16)recovering=true;
        if(recovering){
            bool idr=false;
            for(qsizetype pos=1;(pos=data.indexOf(QByteArrayView("\0\0\1",3),pos))>=0;pos+=3){
                if(pos+3<data.size()&&(data[pos+3]&31)==5){idr=true;break;}
            }
            if(!idr||queued>=18)return;
            recovering=false;
        }
        ++queued;
        pool.start([this,data,seq=revision,frames=ready]{
            if(!frames->push(codec.decode(data)))return;
            QMetaObject::invokeMethod(this,[this,seq,frames]{
                if(seq!=revision)return;
                const auto [frame,completed]=frames->take();
                queued-=completed;
                sample(frame);if(seq==revision&&frame.isValid()&&sink)sink->setVideoFrame(frame);
            });
        });
    }
signals:
    void packet(QByteArray bytes);
    void stats(QString message);
    void failed(QString error);
};
