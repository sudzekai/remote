#include "bridge.h"
#include "crashes.h"

Bridge::~Bridge() {disk.waitForDone();preparation.waitForDone();cancelPreviews();previews.waitForDone();rtc.stop();keepAwake(false);}

qint64 Bridge::monotonicMs() const { return GetTickCount64(); }

void Bridge::keepAwake(bool enable) {
    if(awake==enable)return;
    if(SetThreadExecutionState(ES_CONTINUOUS|(enable?(ES_SYSTEM_REQUIRED|ES_DISPLAY_REQUIRED):0)))
        awake=enable;
}

Bridge::Bridge(Tray &controller, const QString &dataDir)
    : settings(dataDir+"/Remote.ini",QSettings::IniFormat),
      accounts(dataDir+"/Accounts.ini",QSettings::IniFormat),
      tray(controller) {
    if(accounts.childGroups().contains("login")){
        accounts.remove("login");
        accounts.sync();
    }
    connect(&mediaDevices,&QMediaDevices::audioInputsChanged,this,[this]{
        inputs=QMediaDevices::audioInputs();
        emit devicesChanged(false,true);
    });
    connect(&mediaDevices,&QMediaDevices::audioOutputsChanged,this,[this]{
        outputs=QMediaDevices::audioOutputs();
        auto d=outputs.value(savedDevice(true)-1);
        bool ok=audio.selectOutput(d)&&preview.selectOutput(d);
        emit devicesChanged(true,ok);
    });
    connect(&heartbeat,&QTimer::timeout,this,[this]{
        std::erase_if(remoteVideo,[](const auto &entry){return entry.second->idle();});
    });
    preparation.setMaxThreadCount(1);
    disk.setMaxThreadCount(1);
    previews.setMaxThreadCount(2);
    auto screensChanged=[this]{emit displaysChanged();};
    connect(qGuiApp,&QGuiApplication::screenAdded,this,screensChanged);
    connect(qGuiApp,&QGuiApplication::screenRemoved,this,screensChanged);
    connect(qGuiApp,&QGuiApplication::primaryScreenChanged,this,screensChanged);
    endAlert.setSingleShot(true);
    connect(&endAlert,&QTimer::timeout,this,[this]{alerts.leave();});
    configureKeys();
    connect(&keyPoll,&QTimer::timeout,this,[this]{
        if(!joined)return;
        for(int i=0;i<3;i++){
            bool on=Audio::pressed(keys[i]);
            if(on!=held[i]){held[i]=on;if(on||i==2)emit shortcut(i,on);}
        }
    });
    keyPoll.start(20);
    net.setAutoDeleteReplies(true);
    auto out=outputs.value(savedDevice(true)-1);
    audio.selectOutput(out);preview.selectOutput(out);
    for(auto a:{&audio,&preview}){
        a->setMaster(sound("master",100));
        a->setInputLevels(sound("gain",100),sound("gate",-70));
    }
    rtc.security=[this](QString state){
        if(state=="ready"){
            for(auto it=pendingDevices.cbegin();it!=pendingDevices.cend();++it)
                accounts.setValue(it.key(),it.value());
            accounts.sync();
            pendingDevices.clear();
        }
        emit callSecurity(state);
        if(state=="denied")QTimer::singleShot(0,this,[this]{
            if(joined)emit eventData({{"op","voiceDenied"},{"text","Не удалось проверить ключи звонка"}});
        });
    };
    rtc.signalServer=[this](QVariantMap data){if(joined)send(data);};
    rtc.receive=[this](const QByteArray &packet){receiveMedia(packet);};
    rtc.feedback=[this](bool cam,bool key,int loss){(cam?webcam:video).feedback(key,loss);};
    rtc.congestion=[this](bool busy){video.congested=busy;webcam.congested=busy;};
    connect(this,&Bridge::offline,this,[]{Crashes::event(Crashes::Disconnected);});
    connect(this,&Bridge::eventData,this,[](const QVariantMap &data){
        if(data.value("op")=="welcome")Crashes::event(Crashes::Connected);
    });
    rtc.failed=[this]{if(joined){Crashes::event(Crashes::MediaFailure);emit mediaFailed();}};
    auto transport=[this](const QByteArray &data){
        if(joined&&!data.isEmpty()&&(data[0]!='S'||video.wanted))rtc.publish(data);
    };
    connect(&audio,&Audio::packet,this,transport);
    connect(&video,&Video::packet,this,transport);
    connect(&webcam,&Video::packet,this,transport);
    connect(&webcam,&Video::failed,this,[this](QString reason){stopCamera();emit note(reason);});
    connect(&video,&Video::stats,this,&Bridge::stats);
    connect(&audio,&Audio::failed,this,[this]{emit note("Звук источника недоступен");});
    connect(&video,&Video::failed,this,[this](QString why){stopShare();emit note(why);});
    connect(&heartbeat,&QTimer::timeout,this,[this]{if(socket){pingTime.start();socket->write("{\"op\":\"ping\"}\n");}});
    retry.setSingleShot(true);
    renew.setSingleShot(true);
    deadline.setSingleShot(true);
    connect(&retry,&QTimer::timeout,this,&Bridge::resumeSession);
    connect(&renew,&QTimer::timeout,this,[this]{
        if(!refreshToken.isEmpty()&&!signingOut)send({{"op","refresh"},{"refresh",refreshToken}});
    });
    connect(&deadline,&QTimer::timeout,this,[this]{interrupted("Сервер не отвечает");});
}
