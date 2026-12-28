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
        params.bEnableFrameSkip=true;params.uiIntraPeriod=fps;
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
        return QByteArray(bs.eFrameType==videoFrameTypeIDR?"VKH":"VDH")+payload.toBase64();
    }
    QVideoFrame decode(const QByteArray &packet){
        if(!dec){
            if(packet[1]!='K'||WelsCreateDecoder(&dec)!=0||!dec)return {};
            SDecodingParam p{};p.sVideoProperty.eVideoBsType=VIDEO_BITSTREAM_AVC;
            if(dec->Initialize(&p)!=0){reset();return {};}
        }
        auto data=QByteArray::fromBase64(packet.mid(3));
        if(data.isEmpty())return {};
        SBufferInfo info{};unsigned char *buffers[3]{};
        dec->DecodeFrameNoDelay(reinterpret_cast<const unsigned char*>(data.constData()),data.size(),buffers,&info);
        if(info.iBufferStatus!=1)return {};
        auto &s=info.UsrData.sSystemBuffer;
        if(s.iWidth<1||s.iHeight<1||s.iWidth>2560||s.iHeight>1440)return {};
        QVideoFrame frame(QVideoFrameFormat({s.iWidth,s.iHeight},QVideoFrameFormat::Format_YUV420P));
        if(!frame.map(QVideoFrame::WriteOnly))return {};
        for(int i=0;i<3;i++)libyuv::CopyPlane(buffers[i],s.iStride[i!=0],frame.bits(i),frame.bytesPerLine(i),s.iWidth>>(i?1:0),s.iHeight>>(i?1:0));
        frame.unmap();return frame;
    }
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
    int revision=0,queued=0,height=1080,fps=60,rate=8000000,frames=0;
    qint64 last=-1000,mark=0;
    QElapsedTimer clock;
public:
    std::function<void(QImage)> thumbnail;
    void sample(const QVideoFrame &frame){
        if(!thumbnail||!frame.isValid())return;
        auto f=std::move(thumbnail);thumbnail={};f(frame.toImage());
    }
    bool sharing=false;
    std::atomic<int> maxHeight{1440},maxFPS{60},maxRate{24000000},quality{100};
    std::atomic<bool> wanted{false},forceKey{false};
    qint64 lastSlow=-3000;
    void audience(bool value){
        if(value&&!wanted)forceKey=true;
        wanted=value;
    }
    void reduce(){
        if(!sharing||clock.elapsed()-lastSlow<2000)return;
        lastSlow=clock.elapsed();quality=std::max(35,quality.load()-15);
    }
    QByteArray compress(const QImage &frame,int h,int fr,int r,qint64 now){
        if(!wanted)return {};
        if(forceKey.exchange(false))codec.reset();
        auto percent=quality.load();
        return codec.encode(frame,std::max(240,std::min(h,maxHeight.load())*(100+percent)/200),
            std::min(fr,maxFPS.load()),std::min(r,maxRate.load()*85/100)*percent/100,now);
    }
    Video(){pool.setMaxThreadCount(1);}
    ~Video(){stop();pool.waitForDone();}
    void output(QVideoSink *s){sink=s;}
    void detach(QVideoSink *s){if(sink==s)sink=nullptr;}
    QStringList sources(){return capture.sources();}
    bool start(int index,int rows,int fr,int mbps){
        stop();height=rows;fps=fr;rate=mbps*1000000;
        clock.start();mark=frames=0;
        auto inflight=std::make_shared<std::atomic_int>(0);
        sharing=capture.start(index,fr,[this,inflight,seq=revision,h=height,r=rate,fr,previous=qint64(-1000)](QImage frame) mutable {
            if(inflight->load()>=3)return;
            auto now=clock.elapsed();
            if(now-previous<1000/std::min(fr,maxFPS.load())-1)return;
            previous=now;++*inflight;
            pool.start([this,frame,now,seq,h,r,fr,inflight]{
                auto data=compress(frame,h,fr,r,now);
                QMetaObject::invokeMethod(this,[this,seq,data,now,w=codec.w,rows=codec.h,frame,inflight]{
                    --*inflight;
                    if(seq!=revision)return;
                    if(data=="error"){emit failed("Ошибка кодирования H.264");return;}
                    if(thumbnail)sample(QVideoFrame(frame));if(sink&&now-last>=66){sink->setVideoFrame(QVideoFrame(frame));last=now;}
                    if(!data.isEmpty()){emit packet(data);++frames;}
                    if(now-mark>=1000){emit stats(QString("%1 × %2   ·   %3 FPS").arg(w).arg(rows).arg(qRound(frames*1000./(now-mark))));mark=now;frames=0;}
                });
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
        wanted=false;quality=100;lastSlow=-3000;thumbnail={};sharing=false;++revision;
        if(camera){camera->stop();session.reset();camera.reset();}
        queued=0;last=-1000;capture.stop();
        pool.clear();pool.start([this]{codec.reset();});
        if(sink)sink->setVideoFrame({});
    }
    void receive(QByteArray data){
        if(sharing||queued>8||data.size()<4)return;
        if(data[2]!='H'){if(data[1]=='K')emit stats("Для просмотра обновите клиент ведущего");return;}
        ++queued;
        pool.start([this,data,seq=revision]{
            auto frame=codec.decode(data);
            QMetaObject::invokeMethod(this,[this,seq,frame]{
                if(seq!=revision)return;
                --queued;sample(frame);if(frame.isValid()&&sink)sink->setVideoFrame(frame);
            });
        });
    }
signals:
    void packet(QByteArray bytes);
    void stats(QString message);
    void failed(QString error);
};
