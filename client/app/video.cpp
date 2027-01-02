#include "bridge.h"
#include "crashes.h"
#include <QBuffer>

static QString cameraLayoutKey(QString address,QString viewer,QString publisher) {
    const QJsonArray tuple{address.toLower(),viewer,publisher};
    return "cameraLayout/"+QString::fromLatin1(QCryptographicHash::hash(QJsonDocument(tuple).toJson(QJsonDocument::Compact),QCryptographicHash::Sha256).toHex());
}

QVariantMap Bridge::cameraLayout(QString viewer,QString publisher) const {
    return settings.value(cameraLayoutKey(loginAddress,viewer,publisher)).toMap();
}

void Bridge::saveCameraLayout(QString viewer,QString publisher,QVariantMap layout) {
    if(viewer.isEmpty()||publisher.isEmpty())return;
    settings.setValue(cameraLayoutKey(loginAddress,viewer,publisher),layout);
    settings.sync();
}

void Bridge::receiveMedia(const QByteArray &line) {
    int i=line.indexOf('|');
    if(!joined||i<=0||i>32||line.size()<i+3)return;
    auto id=QString::fromLatin1(line.first(i));
    if(id==user)return;
    auto b=line.mid(i+1);
    if(b[0]=='V'||b[0]=='C'){
        const auto key=QString(QChar(b[0]))+id;
        auto it=remoteVideo.find(key);
        if(it!=remoteVideo.end()&&streams.contains(key))it->second->receive(b);
    }else if(b[0]=='A'||(b[0]=='S'&&streams.contains("V"+id)))audio.receive(id,b);
}

QString Bridge::screenKey(QScreen *display) {
    auto serial=display->serialNumber();
    if(serial.isEmpty()||serial=="0")return display->name();
    for(auto other:QGuiApplication::screens())
        if(other!=display&&other->model()==display->model()&&other->serialNumber()==serial)return display->name();
    return display->model()+"/"+serial;
}

QVariantList Bridge::displays()const {
    QVariantList result{QVariantMap{{"name","Основной экран"},{"key",""}}};
    int i=0;
    for(auto display:QGuiApplication::screens()){
        auto size=display->size()*display->devicePixelRatio();
        auto title=QString("%1 · %2   %3 × %4").arg(++i).arg(display->model().isEmpty()?display->name():display->model()).arg(size.width()).arg(size.height());
        result.append(QVariantMap{{"name",title},{"key",screenKey(display)}});
    }
    return result;
}

QString Bridge::overlayDisplay()const {return settings.value("overlay/display").toString();}

void Bridge::chooseDisplay(QString key) {settings.setValue("overlay/display",key);settings.sync();}

void Bridge::keepOverlay(QWindow *window,int edge,int offset,bool overlay) {
    if(!window||!window->isVisible())return;
    auto display=QGuiApplication::primaryScreen();
    const auto key=overlay?overlayDisplay():QString();
    for(auto screen:QGuiApplication::screens())if(!key.isEmpty()&&screenKey(screen)==key){display=screen;break;}
    if(!display)return;
    if(window->screen()!=display)window->setScreen(display);
    const QRect area=display->availableGeometry().adjusted(12,12,-12,-12);
    const int dx=qMax(0,area.width()-window->width()),dy=qMax(0,area.height()-window->height());
    const int percent=qBound(0,offset,100);
    const QPoint pos=area.topLeft()+QPoint(edge<2?edge*dx:dx*percent/100,
                                          edge<2?dy*percent/100:(edge-2)*dy);
    if(window->position()!=pos)window->setPosition(pos);
    auto hwnd=reinterpret_cast<HWND>(window->winId());
    if(IsIconic(hwnd)||!IsWindowVisible(hwnd))ShowWindow(hwnd,SW_SHOWNOACTIVATE);
    if(!(GetWindowLongPtrW(hwnd,GWL_EXSTYLE)&WS_EX_TOPMOST)||GetWindow(hwnd,GW_HWNDPREV))
        SetWindowPos(hwnd,HWND_TOPMOST,0,0,0,0,SWP_NOMOVE|SWP_NOSIZE|SWP_NOACTIVATE|SWP_NOOWNERZORDER);
}

void Bridge::requestFrame(QString key) {
    if(!joined||!streams.contains(key)||!key.startsWith('V'))return;
    Video *v=&video;
    if(key!="V"+user){
        auto &remote=remoteVideo[key];
        if(!remote)remote=std::make_unique<Video>();
        v=remote.get();
    }
    v->stillAge.start();
    v->thumbnail=[this,key](QImage img){
        auto uri=[&](int size){
            QByteArray bytes;QBuffer buf(&bytes);buf.open(QIODevice::WriteOnly);
            img.scaledToWidth(size,Qt::SmoothTransformation).save(&buf,"JPEG",78);
            return QString("data:image/jpeg;base64,")+QString::fromLatin1(bytes.toBase64());
        };
        if(!img.isNull()){
            if(key!="V"+user)send({{"op","stillDone"},{"stills",QStringList{key}}});
            emit snapshot(key,uri(400),uri(24));
        }
    };
}

int Bridge::screenVolume(QString id) {return audio.level("screen/"+id);}

void Bridge::screenGain(QString id,int value) {audio.screenGain(id,value);emit screenLevelChanged(id,screenVolume(id));}

void Bridge::detachSink(QVideoSink *sink) {
    video.detach(sink);webcam.detach(sink);
    for(auto &[key,source]:remoteVideo)source->detach(sink);
}

void Bridge::attach(QString key,QVideoSink *sink) {
    if(!joined||!streams.contains(key))return;
    if(key=="V"+user)video.output(sink);
    else if(key=="C"+user)webcam.output(sink);
    else{
        auto &v=remoteVideo[key];
        if(!v)v=std::make_unique<Video>();
        v->output(sink);
    }
}

QStringList Bridge::cameras() {
    QStringList names;
    for(auto &device:QMediaDevices::videoInputs())names<<device.description();
    return names;
}

bool Bridge::startCamera(int index) {
    auto devices=QMediaDevices::videoInputs();
    if(!joined||!webcam.webcam(devices.value(index))){emit note("Нет доступной веб-камеры");return false;}
    Crashes::event(Crashes::Camera);
    send({{"op","camera"},{"value",true}});return true;
}

void Bridge::stopCamera() {
    if(webcam.sharing)send({{"op","camera"},{"value",false}});
    webcam.stop();emit cameraEnded();
}

void Bridge::cancelPreviews() {++previewGeneration;previews.clear();}

QVariantList Bridge::sources() {cancelPreviews();return video.sources();}

void Bridge::previewSource(int index) {
    auto grab=video.preview(index);
    if(!grab)return;
    previews.start([this,index,gen=previewGeneration,grab]{
        auto image=grab();
        QByteArray jpeg;QBuffer buf(&jpeg);buf.open(QIODevice::WriteOnly);
        if(!image.isNull())image.save(&buf,"JPEG",78);
        QMetaObject::invokeMethod(this,[this,index,gen,jpeg]{
            if(gen==previewGeneration)emit sourcePreview(index,jpeg.isEmpty()?QString():"data:image/jpeg;base64,"+QString::fromLatin1(jpeg.toBase64()));
        },Qt::QueuedConnection);
    });
}

bool Bridge::share(int source,int height,int fps,bool sound) {
    if(!joined||!video.start(source,height,fps)){emit note("Источник недоступен");return false;}
    Crashes::event(Crashes::Share);
    send({{"op","share"},{"value",true}});
    if(sound)audio.startDesktop(video.soundProcess(source));
    return true;
}

void Bridge::stopShare() {
    if(video.sharing)send({{"op","share"},{"value",false}});
    video.stop();audio.stopDesktop();emit ended();
}

void Bridge::updateMedia(QJsonObject &obj) {
    const auto l=obj["video"].toObject();
    for(auto src:{&video,&webcam}){
        src->maxHeight=std::clamp(l["Height"].toInt(1440),360,1440);
        src->maxFPS=std::clamp(l["FPS"].toInt(60),5,60);
        src->maxRate=1000000*std::clamp(l["Mbps"].toInt(20),1,20);
    }
    audio.presence(obj["list"].toVariant().toList());
    QSet<QString> now;
    for(auto entry:obj["list"].toArray()){
        const auto m=entry.toObject();const auto id=m["id"].toString();
        if(m["screen"].toBool())now.insert("V"+id);
        if(m["camera"].toBool())now.insert("C"+id);
    }
    if(streams.contains("V"+user)&&!now.contains("V"+user)&&video.sharing){
        video.stop();audio.stopDesktop();emit ended();
    }
    if(streams.contains("C"+user)&&!now.contains("C"+user)&&webcam.sharing){
        webcam.stop();emit cameraEnded();
    }
    const auto started=now-streams;
    bool screenStarted=false,cameraStarted=false;
    for(const auto &key:started){
        if(key.startsWith('V'))screenStarted=true;
        if(key.startsWith('C'))cameraStarted=true;
    }
    if(screenStarted)audio.streamCue(false);
    if(cameraStarted)audio.streamCue(true);
    streams=now;
    std::erase_if(remoteVideo,[this](auto &v){return !streams.contains(v.first);});
}
