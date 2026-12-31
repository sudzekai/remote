#include "bridge.h"
#include "crashes.h"
#include <QClipboard>
#include <QRandomGenerator>
#include <QRegularExpression>

QString Bridge::newCallCode(){
    quint32 parts[4];
    QRandomGenerator::system()->fillRange(parts);
    return QString::fromLatin1(QByteArray(reinterpret_cast<const char*>(parts),sizeof parts).toHex());
}

bool Bridge::useCallCode(QString code){
    if(joined)return false;
    code=code.trimmed().toLower();
    if(!QRegularExpression("^[a-f0-9]{32}$").match(code).hasMatch())return false;
    callCode=code;
    return true;
}

void Bridge::copyCallCode(){
    if(!joined||callCode.isEmpty())return;
    auto clipboard=QGuiApplication::clipboard();
    clipboard->setText(callCode);
    QTimer::singleShot(60000,qApp,[clipboard,code=callCode]{
        if(clipboard->text()==code)clipboard->clear();
    });
}

void Bridge::configureKeys() {
    for(int i=0;i<3;i++){
        keys[i]=sound(QString("key%1").arg(i),i==0?845:i==1?836:86);
        held[i]=Audio::pressed(keys[i]);
    }
    audio.talk(sound("ptt",0)?keys[2]:0);
}

int Bridge::savedDevice(bool out)const {
    const auto &list=out?outputs:inputs;
    auto id=settings.value(out?"sound/output":"sound/input").toByteArray();
    for(int i=0;i<list.size();++i)if(list[i].id()==id)return i+1;
    return 0;
}

void Bridge::previewCue(int event) {
    alerts.setMaster(sound("master",100));
    alerts.selectOutput(outputs.value(savedDevice(true)-1));
    if(alerts.join()){alerts.cue(event,true);endAlert.start(650);}
}

void Bridge::micFeedback(bool muted) {
    if(joined)audio.cue(muted?Audio::Mute:Audio::Unmute);
}

void Bridge::messageSound(bool mention) {
    if(joined){audio.messageCue(mention);return;}
    if(sound("headphonesMuted",0)||!sound("master",100)||endAlert.isActive())return;
    alerts.setMaster(sound("master",100));
    alerts.selectOutput(outputs.value(savedDevice(true)-1));
    if(alerts.join()){alerts.messageCue(mention);endAlert.start(600);}
}

QStringList Bridge::speakers()const {return audio.speakers();}

void Bridge::option(QString key,int value) {settings.setValue("sound/"+key,value);settings.sync();configureKeys();}

void Bridge::notifications(int mode) {settings.setValue("sound/notifications",mode);}

int Bridge::sound(QString key,int fallback) {
    return settings.value("sound/"+key,fallback).toInt();
}

int Bridge::deviceIndex(bool out) {return savedDevice(out);}

QStringList Bridge::devices(bool out) {
    QStringList result{"По умолчанию"};
    for(auto d:(out?outputs:inputs))result<<d.description();
    return result;
}

bool Bridge::chooseDevice(bool out,int index) {
    const auto &list=out?outputs:inputs;
    if(index<0||index>list.size())return false;
    auto d=list.value(index-1);
    if(out){
        if(!audio.selectOutput(d))return false;
        if(!preview.selectOutput(d)){audio.selectOutput(outputs.value(savedDevice(true)-1));return false;}
    }
    settings.setValue(out?"sound/output":"sound/input",d.id());
    settings.sync();
    return true;
}

void Bridge::levels(int gain,int db) {
    settings.setValue("sound/gain",gain);settings.setValue("sound/gate",db);
    audio.setInputLevels(gain,db);preview.setInputLevels(gain,db);
}

void Bridge::noise(bool enabled) {settings.setValue("sound/noise",int(enabled));}

bool Bridge::muted(QString id) {return audio.muted(id);}

void Bridge::muteUser(QString id,bool on) {audio.muteUser(id,on);}

int Bridge::volume(QString id) {return audio.level(id);}

void Bridge::setVolume(QString id,int value) {audio.change(id,value);}

void Bridge::master(int value) {settings.setValue("sound/master",value);audio.setMaster(value);preview.setMaster(value);}

bool Bridge::testMic(QString device,bool rn) {
    preview.leave();
    audio.stopMic();
    if(preview.join()&&preview.startMic(device,rn,true))return true;
    preview.leave();return false;
}

bool Bridge::testNoise(bool on) {return preview.setSuppression(on);}

float Bridge::testLevel() {return preview.testLevel();}

void Bridge::stopTest() {preview.leave();}

QString Bridge::inputId(int index) {return QString::fromLatin1(inputs.value(index-1).id().toHex());}

bool Bridge::isKrisp(int index) {
    return (index>0?inputs.value(index-1):QMediaDevices::defaultAudioInput()).description().contains("Krisp",Qt::CaseInsensitive);
}

void Bridge::deafen(bool muted) {
    audio.deafen(muted);
    if(joined)previewCue(muted?Audio::Deaf:Audio::Undeaf);
    send({{"op","deaf"},{"value",muted}});
    if(muted)send({{"op","mute"},{"value",true}});
}

bool Bridge::join(bool on,bool mutedOutput) {
    if(on&&callCode.isEmpty())return false;
    if(on)audio.deafen(mutedOutput);
    if(on&&!audio.join()){emit note("Не удалось открыть устройство вывода звука");return false;}
    if(on&&!rtc.start(roomId,user,callCode,mutedOutput)){audio.leave();emit note("Не найден RemoteMedia.exe");return false;}
    if(!on){callCode.clear();cancelPreviews();rtc.stop();keepAwake(false);stopShare();stopCamera();remoteVideo.clear();audio.leave();}
    Crashes::event(on?Crashes::Joined:Crashes::Left);
    joined=on;
    if(!on||mutedOutput)send({{"op","mute"},{"value",true}});
    if(!on)send({{"op","voice"},{"value",false}});
    return joined;
}

bool Bridge::mic(bool on,QString device,bool rn) {
    if(!on)audio.stopMic();
    else if(!audio.startMic(device,rn)){emit note("Микрофон недоступен");on=false;}
    send({{"op","mute"},{"value",!on}});
    return on;
}
