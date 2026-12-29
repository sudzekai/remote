#pragma once
#include "loopback.h"
#include <QAudioSource>
#include <QAudioSink>
#include <QMediaDevices>
#include <QTimer>
#include <QSettings>
#include <QSet>
#include <QVariant>
#include <QUrl>
#include <array>
#include <deque>
#include <map>
#include <cmath>
#include <opus/opus.h>
#include <rnnoise.h>
#include <speex/speex_echo.h>

class Audio : public QObject {
    Q_OBJECT
    struct Player {
        OpusDecoder *decoder=opus_decoder_create(48000,1,nullptr);
        std::deque<short> queue;
        float volume=1, gain=1, envelope=0, applied=0;
        bool voice=false,playing=false;
        int waiting=0;
        void mixInto(std::array<float,480> &mix){
            if(queue.empty()){waiting=0;playing=false;applied=0;return;}
            // Prefill three 20 ms packets. Short utterances must still play.
            if(!playing&&queue.size()<2880&&++waiting<6)return;
            playing=true;
            int count=int(std::min<size_t>(480,queue.size()));
            if(voice){
                double energy=0;
                for(int i=0;i<count;++i)energy+=double(queue[i])*queue[i];
                float rms=float(std::sqrt(energy/count));
                if(rms>115){
                    envelope=std::max(rms,envelope*.995f);
                    float target=std::clamp(3000.f/envelope,1.f,4.f);
                    gain+=(target-gain)*(target<gain?.28f:.025f);
                }
            }
            float target=volume*gain;
            float step=(target-applied)/count;
            bool tail=queue.size()<=480;
            for(int i=0;i<count;i++){
                applied+=step;
                float fade=tail?std::min(1.f,(count-i-1)/96.f):1.f;
                mix[i]+=queue.front()*applied*fade;queue.pop_front();
            }
            if(tail){playing=false;applied=0;waiting=0;}
        }
        ~Player(){if(decoder)opus_decoder_destroy(decoder);}
    };
    QSettings &prefs;
    QString space,me;
    QSet<QString> callers;
    std::map<QString,Player> players;
    std::deque<short> tone;
    QTimer tick;
    std::unique_ptr<QAudioSink> output;
    std::unique_ptr<QAudioSource> input;
    QIODevice *speaker=nullptr;
    QByteArray pending;
    OpusEncoder *speech=nullptr,*system=nullptr;
    DenoiseState *rn=nullptr;
    SpeexEchoState *echo=nullptr;
    loopback::Source desktop;
    bool active=false,deaf=false;
    bool monitoring=false;
    std::deque<short> monitorQueue;
    float monitorLevel=0;
    QHash<QString,quint64> speaking;
    int talkKey=0;
    float micGain=1,gateGain=0;
    int threshold=-70,hold=0;
    QAudioDevice outputDevice;
    float master=1;
    std::array<float,480> lookahead{};
    float limiter=1,previousLimit=1;
    static QAudioFormat format(int n){
        QAudioFormat f;f.setSampleRate(48000);f.setChannelCount(n);f.setSampleFormat(QAudioFormat::Int16);return f;
    }
    void chime(bool entering){
        tone.clear();
        double phase=0;
        for(int i=0;i<8500;i++){
            double t=i/8500.;
            phase+=6.28318530718*(entering?480+510*t:940-490*t)/48000.;
            tone.push_back(short(4800*std::sin(phase)*std::min(t*30,1.)*std::pow(1-t,1.8)));
        }
    }
    void render(short *pcm){
            std::array<float,480> mix{};
            for(auto &[key,p]:players)p.mixInto(mix);
            for(auto &sample:mix){
                if(monitorQueue.empty())break;
                sample+=monitorQueue.front();
                monitorQueue.pop_front();
            }
            float peak=1;
            for(float &v:mix){
                if(!tone.empty()){v+=tone.front();tone.pop_front();}
                v=deaf?0.f:v*master;
                peak=std::max(peak,std::abs(v));
            }
            // Attenuate the whole waveform before a loud transient, never flatten individual peaks.
            float nextLimit=std::min(1.f,28500.f/peak);
            float endGain=std::min({previousLimit,nextLimit,limiter+.035f*(1.f-limiter)});
            short reference[480];
            for(int i=0;i<480;i++){
                float sample=deaf?0.f:lookahead[i]*(limiter+(endGain-limiter)*(i+1)/480.f);
                pcm[2*i]=pcm[2*i+1]=reference[i]=short(sample);
            }
            lookahead=mix;limiter=endGain;previousLimit=nextLimit;
            if(echo)speex_echo_playback(echo,reference);
    }
    void pump(){
        if(!speaker||!output)return;
        for(int count=0;count<6&&output->bytesFree()>=1920;count++){
            short pcm[960];
            render(pcm);
            if(speaker->write(reinterpret_cast<char*>(pcm),sizeof pcm)!=sizeof pcm)break;
        }
    }
    void encode(OpusEncoder *enc,char type,const short *samples){
        if(!enc)return;
        unsigned char encoded[1500];
        int n=opus_encode(enc,samples,960,encoded,sizeof encoded);
        if(n>0)emit packet(QByteArray(1,type)+QByteArray(reinterpret_cast<char*>(encoded),n));
    }
    void readMic(QIODevice *io){
        pending+=io->readAll();
        while(pending.size()>=1920){
            short in[960],clean[960];memcpy(in,pending.constData(),1920);pending.remove(0,1920);
            for(int k:{0,480}){
                if(echo)speex_echo_capture(echo,in+k,clean+k);
                else memcpy(clean+k,in+k,960);
                if(rn){
                    float frame[480];for(int i=0;i<480;i++)frame[i]=clean[k+i];
                    rnnoise_process_frame(rn,frame,frame);
                    for(int i=0;i<480;i++)clean[k+i]=short(std::clamp(frame[i],-32767.f,32767.f));
                }
            }
            double power=0;
            float peak=1;
            for(short s:clean){power+=double(s)*s;peak=std::max(peak,std::abs(float(s)));}
            float gain=std::min(micGain,32000.f/peak);
            float rms=float(std::sqrt(power/960))*gain/32768.f;
            monitorLevel=std::max(rms,monitorLevel*.8f);
            // 240 ms hold between syllables, 2 ms attack and 20 ms release.
            if(threshold<=-70||rms>=std::pow(10.f,threshold/20.f))hold=12;
            else if(hold>0)--hold;
            bool open=hold>0;
            bool transmit=open||gateGain>0;
            for(auto &s:clean){
                gateGain=std::clamp(gateGain+(open?1.f/96:-1.f/960),0.f,1.f);
                s=short(s*gain*gateGain);
            }
            if(monitoring){
                if(monitorQueue.size()>2880)monitorQueue.clear();
                monitorQueue.insert(monitorQueue.end(),clean,clean+960);
            }else if(gain>0&&transmit&&(!talkKey||pressed(talkKey))){
                if(rms>0.006f)speaking[me]=GetTickCount64()+270;
                encode(speech,'A',clean);
            }
        }
    }
public:
    explicit Audio(QSettings &s):prefs(s){
        tick.setTimerType(Qt::PreciseTimer);connect(&tick,&QTimer::timeout,this,&Audio::pump);
    }
    ~Audio(){leave();}
    void identity(QString server,QString user){
        space="volume/"+QString((server+"|"+user).toUtf8().toHex())+"/";me=user;
    }
    void messageCue(bool mention){
        if(!active||deaf||master==0||!tone.empty())return;
        const int length=mention?11040:7680;
        for(int i=0;i<length;++i){
            const double t=i/48000.,phase=6.283185307*t*(mention?880:660);
            const double envelope=std::min(1.,t*140)*std::exp(-22*t)*(1.-double(i)/length);
            tone.push_back(short(4900*envelope*(std::sin(phase)+.18*std::sin(phase*2.03))));
        }
    }
    void streamCue(bool camera){
        if(!active||deaf||master==0||tone.size()>18000)return;
        // Two soft pulses for the camera, a rising sweep for screen sharing.
        const int count=camera?9600:12000;
        double phase=0;
        for(int i=0;i<count;i++){
            const double t=double(i)/count;
            const double x=camera?std::fmod(t*2,1.):t;
            const double hz=camera?(t<.5?870.:1120.):410.+390.*t;
            phase+=6.28318530718*hz/48000.;
            double envelope=std::min(1.,x*18.)*std::pow(1.-x,1.35);
            tone.push_back(short(4900*envelope*(std::sin(phase)+.12*std::sin(2*phase))));
        }
    }
    void presence(const QVariantList &list){
        QSet<QString> next;
        for(auto &entry:list){
            auto p=entry.toMap();auto id=p["id"].toString();
            if(p["voice"].toBool()&&id!=me)next.insert(id);
        }
        if(active){
            if(!(next-callers).empty())chime(true);
            else if(!(callers-next).empty())chime(false);
        }
        callers=next;
        std::erase_if(players,[&](auto &v){return !callers.contains(v.first.mid(1));});
    }
    void receive(QString id,QByteArray bytes){
        if(!active||!callers.contains(id)||bytes.size()<2||bytes.size()>8192)return;
        auto type=bytes[0];
        auto [it,created]=players.try_emplace(QString(QChar(type))+id);
        auto &p=it->second;
        if(created){
            p.voice=type=='A';
            p.volume=p.voice?(muted(id)?0.f:level(id)/100.f):level("screen/"+id)/100.f;
        }
        auto b=bytes.mid(1);
        if(!p.decoder||b.isEmpty())return;
        short samples[960];
        int n=opus_decode(p.decoder,reinterpret_cast<const unsigned char*>(b.data()),b.size(),samples,960,0);
        if(n<=0)return;
        if(p.voice){
            double power=0;for(int i=0;i<n;++i)power+=double(samples[i])*samples[i];
            if(power>n*40000.)speaking[id]=GetTickCount64()+300;
        }
        if(p.queue.size()>14400){
            p.queue.erase(p.queue.begin(),p.queue.end()-2880);
            p.applied=0;
        }
        p.queue.insert(p.queue.end(),samples,samples+n);
    }
    int level(QString id)const{return std::clamp(prefs.value(space+id,100).toInt(),0,400);}
    bool muted(QString id)const{return prefs.value(space+"mute/"+id,false).toBool();}
    void muteUser(QString id,bool on){prefs.setValue(space+"mute/"+id,on);change(id,level(id));}
    void change(QString id,int value){
        value=std::clamp(value,0,400);
        prefs.setValue(space+id,value);
        if(auto it=players.find("A"+id);it!=players.end())it->second.volume=muted(id)?0.f:value/100.f;
    }
    void screenGain(QString id,int value){
        value=std::clamp(value,0,400);prefs.setValue(space+"screen/"+id,value);
        if(auto it=players.find("S"+id);it!=players.end())it->second.volume=value/100.f;
    }
    void setMaster(int value){master=std::clamp(value,0,100)/100.f;}
    void deafen(bool muted){
        deaf=muted;
        lookahead.fill(0);
        if(output)output->setVolume(muted?0.f:1.f);
        if(muted)stopMic();
    }
    void setInputLevels(int percent,int db){
        micGain=std::clamp(percent,0,300)/100.f;threshold=std::clamp(db,-70,0);
    }
    bool selectOutput(QAudioDevice device){
        if(!active){outputDevice=device;return true;}
        return openOutput(device);
    }
    bool openOutput(QAudioDevice device){
        auto d=device.isNull()?QMediaDevices::defaultAudioOutput():device;
        if(d.isNull())return false;
        auto sink=std::make_unique<QAudioSink>(d,format(2));
        sink->setBufferSize(7680);sink->setVolume(deaf?0.f:1.f);
        auto io=sink->start();
        if(!io)return false;
        if(output)output->stop();
        outputDevice=device;output=std::move(sink);speaker=io;
        return true;
    }
    bool join(){
        if(active)return true;
        if(!openOutput(outputDevice))return false;
        active=true;tick.start(5);pump();return true;
    }
    void leave(){
        active=false;deaf=false;tick.stop();stopMic();stopDesktop();speaker=nullptr;
        lookahead.fill(0);limiter=previousLimit=1;
        if(output)output->stop();output.reset();players.clear();tone.clear();speaking.clear();
    }
    void stopMic(){
        if(input){input->stop();input.reset();}
        if(speech)opus_encoder_destroy(speech);speech=nullptr;
        if(rn)rnnoise_destroy(rn);rn=nullptr;
        if(echo)speex_echo_state_destroy(echo);echo=nullptr;
        pending.clear();monitoring=false;monitorQueue.clear();monitorLevel=0;gateGain=0;hold=0;
    }
    static bool pressed(int code){
        auto down=[](int vk){return (GetAsyncKeyState(vk)&0x8000)!=0;};
        return code&&down(code&255)&&(!(code&256)||down(VK_CONTROL))&&(!(code&512)||down(VK_SHIFT))&&(!(code&1024)||down(VK_MENU));
    }
    void talk(int key){talkKey=key;}
    QStringList speakers()const{
        QStringList result;
        auto now=GetTickCount64();
        for(auto it=speaking.cbegin();it!=speaking.cend();++it)if(it.value()>now)result<<it.key();
        return result;
    }
    float testLevel()const{return monitorLevel;}
    bool setSuppression(bool on){
        if(on&&!rn)rn=rnnoise_create(nullptr);
        if(!on&&rn){rnnoise_destroy(rn);rn=nullptr;}
        return !on||rn;
    }
    bool startMic(QString name,bool suppress,bool localOnly=false){
        stopMic();
        if(!active||deaf)return false;
        auto device=QMediaDevices::defaultAudioInput();
        for(auto &d:QMediaDevices::audioInputs())if(d.id().toHex()==name.toLatin1())device=d;
        if(device.isNull()||(!name.isEmpty()&&device.id().toHex()!=name.toLatin1()))return false;
        monitoring=localOnly;
        if(!monitoring){
            speech=opus_encoder_create(48000,1,OPUS_APPLICATION_VOIP,nullptr);
            if(!speech)return false;
            opus_encoder_ctl(speech,OPUS_SET_BITRATE(48000));
            echo=speex_echo_state_init(480,9600);
            int rate=48000;if(echo)speex_echo_ctl(echo,SPEEX_ECHO_SET_SAMPLING_RATE,&rate);
        }
        if(!setSuppression(suppress&&!device.description().contains("Krisp",Qt::CaseInsensitive))){stopMic();return false;}
        input=std::make_unique<QAudioSource>(device,format(1));input->setBufferSize(7680);
        auto io=input->start();
        if(!io){stopMic();return false;}
        connect(io,&QIODevice::readyRead,this,[this,io]{readMic(io);});
        return true;
    }
    void startDesktop(DWORD windowPid){
        stopDesktop();
        system=opus_encoder_create(48000,1,OPUS_APPLICATION_AUDIO,nullptr);
        if(!system){emit failed();return;}
        opus_encoder_ctl(system,OPUS_SET_BITRATE(96000));
        desktop.start(this,windowPid?windowPid:GetCurrentProcessId(),windowPid!=0,[this](QByteArray pcm){
            if(pcm.isEmpty()){stopDesktop();emit failed();return;}
            encode(system,'S',reinterpret_cast<const short*>(pcm.constData()));
        });
    }
    void stopDesktop(){desktop.stop();if(system)opus_encoder_destroy(system);system=nullptr;}
signals:
    void packet(QByteArray bytes);
    void failed();
};
