#include "app/window.h"
#include "app/crashes.h"
#include <QQmlExpression>
#include <QEventLoop>
#include <QMouseEvent>
#include <QUuid>
#include <QSslConfiguration>
#include <QSslSocket>

// Optional integration test against the loopback TLS fixture in api/tokens_test.go.
static bool reconnectTest(Bridge &bridge,int port){
    QFile file(qEnvironmentVariable("REMOTE_TEST_CERT"));
    if(!file.open(QIODevice::ReadOnly))return false;
    auto config=QSslConfiguration::defaultConfiguration();
    config.addCaCertificate(QSslCertificate(file.readAll(),QSsl::Der));
    QSslConfiguration::setDefaultConfiguration(config);
    const auto address="127.0.0.1:"+QString::number(port);
    QString room,other;int views=0;bool received=false;
    int welcomes=0,retries=0;
    bool restored=false,offline=false;
    QObject scope;
    QObject::connect(&bridge,&Bridge::eventData,&scope,[&](QVariantMap data){
        if(data["op"]=="snapshot")++views;
        if(data["op"]=="chat"&&data["serverId"]=="legacy")received=true;
        if(data["op"]!="welcome")return;
        bridge.send({{"op","view"},{"serverId","legacy"}});
        room=data["serverId"].toString();
        restored=data["restored"].toBool();
        if(data["remembered"].toBool()&&!data.contains("tokens"))++welcomes;
    });
    QObject::connect(&bridge,&Bridge::reconnecting,&scope,[&](int,int){++retries;});
    QObject::connect(&bridge,&Bridge::offline,&scope,[&](QString why){offline=true;if(!why.isEmpty())qWarning()<<why;});
    auto wait=[](auto ready){
        QElapsedTimer timer;timer.start();
        while(!ready()&&timer.elapsed()<7000)QCoreApplication::processEvents(QEventLoop::AllEvents,20);
        if(!ready())fprintf(stderr,"timeout waiting for event\n");return ready();
    };
    bridge.login(address,{},{{"op","login"},{"login","user"},{"password","previous"}},true);
    if(!wait([&]{return welcomes==1&&views==1;}))return false;
    QTemporaryDir fixture;
    QFile upload(fixture.filePath("chunk-remote-test-"+QUuid::createUuid().toString(QUuid::Id128)+".bin"));
    if(!upload.open(QIODevice::WriteOnly)||upload.write(QByteArray(4200100,'x'))!=4200100)return false;
    upload.close();
    QVariantMap transfer;
    QObject::connect(&bridge,&Bridge::draftsChanged,&scope,[&](QVariantList jobs){if(!jobs.isEmpty())transfer=jobs.first().toMap();});
    bridge.attachUrls({QUrl::fromLocalFile(upload.fileName())});
    if(!wait([&]{return transfer["done"].toLongLong()>=2097152;})){qWarning()<<"chunk upload"<<transfer["error"];return false;}
    const auto uploadId=transfer["id"].toString();
    bridge.draftAction(uploadId,"pause");
    if(transfer["state"]!="paused")return false;
    bridge.draftAction(uploadId,"resume");
    auto socket=bridge.findChild<QSslSocket*>();
    if(!socket)return false;
    socket->abort();
    if(!wait([&]{return welcomes==2&&views==2;})||!restored||retries!=1)return false;
    bridge.closeRoom({});
    bridge.login(address,{},{{"op","login"},{"login","user"},{"serverId",room}},true);
    if(!wait([&]{return welcomes==3&&views==3;}))return false;
    if(!wait([&]{return transfer["state"]=="ready"&&transfer["id"]==uploadId;})){qWarning()<<"resume"<<transfer["error"];return false;}
    QVariantMap published,download;
    QObject::connect(&bridge,&Bridge::eventData,&scope,[&](QVariantMap data){
        if(data["op"]=="chat"&&!data["attachments"].toList().isEmpty())published=data["attachments"].toList().first().toMap();
        if(data["op"]=="batch"&&data["ok"].toBool())bridge.batchResult(true);
    });
    QObject::connect(&bridge,&Bridge::downloadChanged,&scope,[&](QString,QVariantMap item){download=item;});
    bridge.send({{"op","chat"},{"serverId","legacy"},{"files",QVariantList{transfer["key"]}}});
    if(!wait([&]{return !published.isEmpty();}))return false;
    received=false;
    bridge.fetchFile(published,"get");
    if(!wait([&]{return download["done"].toLongLong()>0;}))return false;
    bridge.fetchFile(published,"pause");
    if(download["state"]!="paused")return false;
    bridge.fetchFile(published,"get");
    if(!wait([&]{return download["state"]=="ready";})){qWarning()<<"download"<<download["error"];return false;}
    QFile copy(QUrl(download["url"].toString()).toLocalFile());
    if(!copy.open(QIODevice::ReadOnly)||copy.readAll()!=QByteArray(4200100,'x'))return false;
    copy.close();
    if(QFileInfo(copy).fileName().startsWith("chunk-remote-test-"))copy.remove();
    QTemporaryDir second;
    if(!second.isValid())return false;
    Tray tray2;
    Bridge peer(tray2,second.path());
    bool logged=false;
    int a=0,b=0;
    QObject::connect(&peer,&Bridge::eventData,&scope,[&](QVariantMap data){
        if(data["op"]=="welcome"){
            for(auto entry:data["rooms"].toList())if(entry.toMap()["id"]!="legacy")other=entry.toMap()["id"].toString();
            peer.send({{"op","view"},{"serverId","legacy"}});
        }
        if(data["op"]=="snapshot")logged=true;
    });
    QObject::connect(&bridge,&Bridge::callSecurity,&scope,[&](QString status){if(status=="ready")++a;});
    QObject::connect(&peer,&Bridge::callSecurity,&scope,[&](QString status){if(status=="ready")++b;});
    peer.login(address,{},{{"op","login"},{"login","admin"},{"password","previous"}},false);
    if(!wait([&]{return logged&&views==3&&!other.isEmpty();})){qWarning()<<"peer login";return false;}
    if(!bridge.join(true,true)||!wait([&]{return a==1;})){qWarning()<<"first voice";return false;}
    if(!peer.join(true,true)||!wait([&]{return a==2&&b==1;})){qWarning()<<"second voice"<<a<<b;return false;}
    logged=false;
    peer.send({{"op","view"},{"serverId",other}});
    if(!wait([&]{return logged;}))return false;
    peer.send({{"op","chat"},{"serverId","legacy"},{"text","background"}});
    if(!wait([&]{return received;})||a!=2||b!=1)return false;
    peer.join(false,false);
    if(!wait([&]{return a==3;})){qWarning()<<"leave";return false;}
    logged=false;
    peer.send({{"op","view"},{"serverId","legacy"}});
    if(!wait([&]{return logged;}))return false;
    if(!peer.join(true,true)||!wait([&]{return a==4&&b==2;})){qWarning()<<"rejoin";return false;}
    peer.join(false,false);
    bridge.join(false,false);
    bool searchHit=false,acknowledged=false;
    QObject::connect(&bridge,&Bridge::eventData,&scope,[&](QVariantMap data){
        if(data["op"]=="historyPage"&&data["seq"].toInt()==12)
            searchHit=data["history"].toList().size()==1&&data["history"].toList().first().toMap()["text"]=="background";
        if(data["op"]=="batch"&&data["ok"].toBool())acknowledged=true;
    });
    bridge.send({{"op","history"},{"query","background"},{"seq",12},{"serverId","legacy"}});
    if(!wait([&]{return searchHit;}))return false;
    bridge.send({{"op","chat"},{"ack",true},{"text","confirmed"},{"serverId","legacy"}});
    if(!wait([&]{return acknowledged;}))return false;
    peer.logout();
    offline=false;
    bridge.logout();
    return wait([&]{return offline;})&&!bridge.stored(address,{},"user",ClientRules::accountScope(room,{}));
}

static int testRoomTransfer(){
    QTemporaryDir tmp;
    if(!tmp.isValid())return 2;
    QFile cert(qEnvironmentVariable("REMOTE_TEST_CERT"));
    if(!cert.open(QIODevice::ReadOnly))return 3;
    auto config=QSslConfiguration::defaultConfiguration();
    config.addCaCertificate(QSslCertificate(cert.readAll(),QSsl::Der));
    QSslConfiguration::setDefaultConfiguration(config);
    Tray tray;
    Bridge bridge(tray,tmp.path());
    QString current,other;
    QVariantMap transfer;
    int seen=0;
    QObject scope;
    QObject::connect(&bridge,&Bridge::draftsChanged,&scope,[&](QVariantList jobs){
        transfer=jobs.empty()?QVariantMap{}:jobs.first().toMap();
    });
    QObject::connect(&bridge,&Bridge::eventData,&scope,[&](QVariantMap m){
        if(m["op"]=="welcome"){
            for(auto item:m["rooms"].toList()){
                auto id=item.toMap()["id"].toString();
                if(id!="legacy")other=id;
            }
            bridge.send({{"op","view"},{"serverId","legacy"}});
        }
        if(m["op"]=="snapshot"){
            current=m["serverId"].toString();
            ++seen;
            qInfo()<<"view"<<seen<<"MaxMB"<<m["storage"].toMap()["MaxMB"].toInt();
        }
    });
    QObject::connect(&bridge,&Bridge::note,&scope,[](QString text){qInfo()<<"note"<<text;});
    auto wait=[](auto ready){
        QElapsedTimer t;t.start();
        while(!ready()&&t.elapsed()<6000)QCoreApplication::processEvents(QEventLoop::AllEvents,10);
        return ready();
    };
    bridge.login("127.0.0.1:"+qEnvironmentVariable("REMOTE_TEST_PORT"),{},{{"op","login"},{"login","admin"},{"password","previous"}},false);
    if(!wait([&]{return seen==1&&!other.isEmpty();}))return 4;
    QFile f(tmp.filePath("local-test.bin"));
    if(!f.open(QIODevice::WriteOnly)||f.write(QByteArray(4200100,'x'))!=4200100)return 5;
    f.close();
    bridge.attachUrls({QUrl::fromLocalFile(f.fileName())});
    if(!wait([&]{return transfer["done"].toLongLong()>=2097152;}))return 6;
    auto id=transfer["id"].toString();
    bridge.draftAction(id,"pause");
    if(transfer["state"]!="paused")return 7;
    qInfo()<<"paused at"<<transfer["done"].toLongLong();
    bridge.draftAction(id,"resume");
    if(!wait([&]{return transfer["state"]=="active";}))return 8;
    bridge.send({{"op","view"},{"serverId",other}});
    if(!wait([&]{return seen==2&&current==other;}))return 9;
    QEventLoop loop;QTimer::singleShot(1500,&loop,&QEventLoop::quit);loop.exec();
    bridge.send({{"op","view"},{"serverId","legacy"}});
    if(!wait([&]{return seen==3&&current=="legacy";}))return 10;
    if(!wait([&]{return transfer["state"]=="ready"||transfer["state"]=="error";}))return 11;
    auto state=transfer["state"].toString();
    qInfo()<<"result"<<state<<transfer["done"].toLongLong()<<transfer["error"].toString();
    bridge.closeRoom({});
    return state=="ready"?0:12;
}

int main(int argc, char **argv) {
    CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED);
    QGuiApplication app(argc,argv);
    if(argc==2&&QString::fromLocal8Bit(argv[1])=="--transfer")return testRoomTransfer();
    TransferQueue queue;
    for(int i=0;i<2000;++i){
        auto job=std::make_shared<TransferQueue::Transfer>();
        job->id=QString::number(i);job->server="room";job->down=true;job->state="ready";
        queue.downloads.append(job);
        queue.complete(job);
    }
    if(!queue.downloads.isEmpty()||queue.recent.size()!=128||!queue.recent.contains("room/1999"))return 1;
    queue.clear();
    if(!queue.recent.isEmpty())return 1;
    if(argc==3&&QString::fromLocal8Bit(argv[1])=="--test-exception"){
        SetErrorMode(SEM_NOGPFAULTERRORBOX|SEM_FAILCRITICALERRORS);
        Crashes::root=QString::fromLocal8Bit(argv[2]);
        Crashes::install(&app);
        qWarning()<<"private-fixture";
        RaiseException(0xE0000123,EXCEPTION_NONCONTINUABLE,0,nullptr);
        return 2;
    }
    QTemporaryDir data;
    if (!data.isValid()) return 1;
    Crashes::root=data.filePath("Reports");
    QProcess fault;
    fault.start(app.applicationFilePath(),{"--test-exception",Crashes::root});
    if(!fault.waitForFinished(15000)||fault.exitCode()==0)return 1;
    auto rows=Crashes::list();
    if(rows.size()!=1||!rows.first().toMap()["text"].toString().contains("0xE0000123")||rows.first().toMap()["text"].toString().contains("private-fixture"))return 1;
    auto exported=data.filePath("export.json");
    if(!Crashes::save(exported,rows.first().toMap()["text"].toString())||!QFileInfo(exported).size())return 1;
    auto report=rows.first().toMap()["id"].toString();
    if(Crashes::list("../"+report).size()!=1)return 1;
    QSettings oldAccounts(data.filePath("Accounts.ini"),QSettings::IniFormat);
    oldAccounts.setValue("login/old","test");oldAccounts.sync();
    Tray tray;
    Bridge bridge(tray,data.path());
    oldAccounts.sync();if(oldAccounts.contains("login/old"))return 1;
    if(int port=qEnvironmentVariableIntValue("REMOTE_TEST_PORT"))return reconnectTest(bridge,port)?0:1;
    QTemporaryDir journal;
    if(!journal.isValid())return 1;
    {
        Bridge previous(tray,journal.path());
        previous.storeDraft("alice","one","**draft**","123");
        previous.saveCameraLayout("alice","bob",{{"left",0.7},{"down",0.3},{"scale",0.25},{"hidden",true}});
    }
    {
        Bridge next(tray,journal.path());
        if(next.loadDraft("alice","one")["reply"]!="123"||next.loadDraft("alice","one")["text"]!="**draft**"||
           !next.loadDraft("bob","one").isEmpty()||!next.loadDraft("alice","two").isEmpty())return 1;
        const auto layout=next.cameraLayout("alice","bob");
        if(layout["scale"].toDouble()!=0.25||layout["left"].toDouble()!=0.7||layout["down"].toDouble()!=0.3||
           !layout["hidden"].toBool()||!next.cameraLayout("alice","other").isEmpty()||!next.cameraLayout("other","bob").isEmpty())return 1;
        next.storeDraft("alice","one","","");
        if(!next.loadDraft("alice","one").isEmpty())return 1;
    }
    AdminLink control;
    Updates updates(false);
    ClientRules rules;
    QQmlApplicationEngine engine;
    bool failed = false;
    QObject::connect(&engine,&QQmlEngine::warnings,[&](const QList<QQmlError> &errors){
        if (!errors.empty()) {failed = true;for(const auto &error:errors)fprintf(stderr,"%s\n",qPrintable(error.toString()));}
    });
    auto window = loadWindow(engine,bridge,rules,updates,control);
    if (!window) return 1;
    auto check = [&](QString script) {
        qInfo() << script;
        QQmlExpression expr(qmlContext(window),window,script);
        if (!expr.evaluate().toBool() || expr.hasError()) {
            fprintf(stderr,"%s: %s\n",qPrintable(script),qPrintable(expr.error().toString()));qCritical() << script << expr.error();
            failed = true;
        }
        QEventLoop loop;
        QTimer::singleShot(100,&loop,&QEventLoop::quit);
        loop.exec();
    };
    check("loginPage.visible && !stage.visible");
    check("address.text='localhost'; persist({op:'serverInfo',serverId:'s1',name:'Room'}); servers.length===1 && selected===0");
    check("persist({op:'welcome',serverId:'s1',name:'Renamed'}); servers.length===1 && scopeOf(servers[0])==='remote-server-id:s1:saved-account-version-2'");
    check("hub.saved()[0].name==='Renamed' && roomField.text==='Renamed'");
    check("rules.matches('alice','Alice','\\u041c\\u0438\\u0440! test_word', ' @Alice ', 'test_word \\u043c\\u0438\\u0440')");
    check("!rules.matches('alice','Alice','alpha beta', '', 'bet')");
    check("rules.sortedFiles([{digest:'x',size:1},{digest:'x',size:3},{size:9}],1,true)[0].size===3");
    check("rules.sortedFiles([{size:1},{size:2}],0,true).length===0");
    check("hub.messageFiles({file:'old',filename:'clip.M4V',removed:true})[0].kind==='video'");
    check("rules.liveFeeds([{id:'b',screen:true,camera:true},{id:'a',camera:true}],'a','b',false,{},true).join()==='Vb,Cb'");
    check("rules.liveFeeds([{id:'b',screen:true,camera:true},{id:'c',camera:true}],'a','b',true,{b:true},false).join()==='Cb'");
    check("soundDialog.open(); soundDialog.visible");
    check("reportsDialog.show(false); reportsDialog.rows.length===1 && !!reportsDialog.current");
    if(qEnvironmentVariableIsSet("REMOTE_UI_CAPTURE"))window->grabWindow().scaledToWidth(1000).save("report.png");
    check("reportsDialog.removeReport(); reportsDialog.removeReport(); reportsDialog.rows.length===0");
    check("reportsDialog.close(); soundDialog.visible");
    check("soundDialog.close(); adminPanel.open(); adminPanel.visible");
    check("reportsDialog.show(true); controlApi.diagnostics({reports:[{id:'api-test',text:'{}'}]}); reportsDialog.rows.length===1");
    check("reportsDialog.close(); adminPanel.visible");
    check("adminPanel.close(); connected=true; me='alice'; stage.visible");
    check("people=[{id:'alice',name:'Alice',voice:true},{id:'bob',name:'Bob',voice:false}]; voicePeople.length===1");
    check("admin=true; soundDialog.open(); soundDialog.visible");
    check("historyModel.clear(); addMessage({id:'alice',name:'A',text:'a',time:10000000});addMessage({id:'alice',name:'A',text:'b',time:10300000});historyModel.get(1).grouped");
    check("addMessage({id:'alice',name:'A',text:'c',time:10600001}); !historyModel.get(2).grouped");
    check("removeHistoryRow(0);!historyModel.get(0).grouped");
    check("historyModel.clear();true");
    int tabIndex=0;
    for(const auto &tab:QStringList{"Звук","Аккаунт","Горячие клавиши","Оверлей","Уведомления","Модерация"}){
        check("soundDialog.tab='"+tab+"'; soundDialog.visible");
        if(qEnvironmentVariableIsSet("REMOTE_UI_CAPTURE"))
            window->grabWindow().scaledToWidth(1000).save(QString("settings%1.png").arg(++tabIndex));
    }
    check("soundDialog.close(); admin=false; !admin");
    check("openProfile('bob'); mini.visible");
    if(qEnvironmentVariableIsSet("REMOTE_UI_CAPTURE"))window->grabWindow().copy(440,160,420,480).save("profile.png");
    check("mini.close(); serverDrawer.open(); serverDrawer.visible");
    check("serverDrawer.visible");
    auto address=window->findChild<QObject*>("serverAddress");
    if(!address){
        auto find=[](auto &self,QQuickItem *item)->QQuickItem*{
            if(item->objectName()=="serverAddress")return item;
            for(auto child:item->childItems())if(auto hit=self(self,child))return hit;
            return nullptr;
        };
        address=find(find,window->contentItem());
    }
    if(!address||address->property("color").value<QColor>()!=window->property("dim").value<QColor>())return 1;
    if(qEnvironmentVariableIsSet("REMOTE_UI_CAPTURE"))window->grabWindow().copy(0,0,350,180).save("drawer.png");
    check("serverDrawer.close(); voiceSpace=true; voiceSpace");
    check("backToChat(); !voiceSpace");
    check("addMessage({id:'alice',name:'Alice',mid:'1',text:'**Hello**'}); historyModel.count===1");
    check("searching=true; searchWords.text='Hello'; messages.count===1");
    check("composer.text='draft'; hub.reconnecting(1,1); reconnectDialog.visible && !!resumeState");
    check("hub.reconnecting(2,2); composer.text==='draft' && retryAttempt===2");
    check("restoreVoice(); !resumeState && composer.text==='draft'");
    check("joined=true; people=[{id:'bob',name:'Bob',voice:true,screen:true,camera:true}]; voiceSpace=true; focused='bob'; showCamera={bob:true}; feeds.includes('Vbob')");
    check("switchFeed('bob',false);watchedFeeds.join()==='Vbob,Cbob'");
    auto visual=[&](QString name){
        auto search=[&](auto &&self,QQuickItem *node)->QQuickItem*{
            if(node->objectName()==name)return node;
            for(auto child:node->childItems())if(auto item=self(self,child))return item;
            return nullptr;
        };
        return search(search,window->contentItem());
    };
    auto overlay=[&]{return visual("floatingCamera");};
    auto moveMouse=[&](QEvent::Type type,QPointF pos){
        QMouseEvent event(type,pos,window->mapToGlobal(pos),type==QEvent::MouseMove?Qt::NoButton:Qt::LeftButton,
                          type==QEvent::MouseButtonRelease?Qt::NoButton:Qt::LeftButton,Qt::NoModifier);
        QCoreApplication::sendEvent(window,&event);
    };
    auto dragOverlay=[&](QPointF from,QPointF delta){
        moveMouse(QEvent::MouseButtonPress,from);
        moveMouse(QEvent::MouseMove,from+delta);
        moveMouse(QEvent::MouseButtonRelease,from+delta);
    };
    auto clickTool=[&](QString name){
        auto item=visual(name);
        if(!item||!item->isVisible()){failed=true;return;}
        const auto p=item->mapToScene(item->boundingRect().center());
        moveMouse(QEvent::MouseButtonPress,p);moveMouse(QEvent::MouseButtonRelease,p);
    };
    auto frame=overlay();
    if(!frame){fprintf(stderr,"no floating camera\n");return 1;}
    auto inside=[&]{
        auto f=overlay();
        return f&&f->x()>=0&&f->y()>=0&&f->x()+f->width()<=f->parentItem()->width()+.01&&f->y()+f->height()<=f->parentItem()->height()+.01;
    };
    if(frame->x()>11||frame->y()<frame->parentItem()->height()/2||!inside())return 1;
    auto injectFrame=[&](QString itemName,QSize size,QColor color){
        auto item=visual(itemName);
        if(!item)return false;
        auto sink=item->property("videoSink").value<QVideoSink*>();
        if(!sink)return false;
        QImage pixels(size,QImage::Format_RGB32);pixels.fill(color);
        sink->setVideoFrame(QVideoFrame(pixels));
        return true;
    };
    if(!injectFrame("mainVideo",{1280,720},QColor("#304463"))||!injectFrame("overlayVideo",{640,480},QColor("#477F71")))return 1;
    check("voiceSpace && cameraOverlayOn");
    if(qEnvironmentVariableIsSet("REMOTE_UI_CAPTURE"))window->grabWindow().scaledToWidth(1000).save("pip321.png");
    if(!inside()||qAbs(frame->width()/frame->height()-4./3.)>.001){fprintf(stderr,"aspect failed\n");return 1;}
    const auto oldWidth=frame->width();
    dragOverlay(frame->mapToScene({oldWidth-8,8}),{60,-32});
    if(frame->width()<=oldWidth||qAbs(frame->width()/frame->height()-4./3.)>.001){fprintf(stderr,"resize failed %f -> %f height %f at %f,%f\n",oldWidth,frame->width(),frame->height(),frame->x(),frame->y());return 1;}
    dragOverlay(frame->mapToScene(frame->boundingRect().center()),{135,-115});
    if(frame->x()<100||!inside()){fprintf(stderr,"drag failed\n");return 1;}
    check("cameraLayout.left>0 && cameraLayout.down<1 && cameraLayout.scale>0.28 && !hub.cameraLayout('other','bob').scale");
    clickTool("overlayToggle");
    check("!cameraOverlayOn && watchedFeeds.join()==='Vbob'");
    check("focused='';!watchedFeeds.length");
    check("focused='bob';!cameraOverlayOn && watchedFeeds.join()==='Vbob' && cameraLayout.left>0");
    if(overlay())return 1;
    clickTool("overlayToggle");
    check("cameraOverlayOn && watchedFeeds.join()==='Vbob,Cbob'");
    if(!inside()||overlay()->x()<100||overlay()->width()<=oldWidth)return 1;
    check("enlarge('Vbob');videoFull && watchedFeeds.join()==='Vbob,Cbob'");
    if(!inside())return 1;
    dragOverlay(overlay()->mapToScene(overlay()->boundingRect().center()),{4000,4000});
    check("setVideoFull(false);width=1060;height=685;!videoFull");
    if(!inside())return 1;
    check("width=1300;height=810;true");
    clickTool("switchFeed");
    check("showCamera.bob && watchedFeeds.join()==='Cbob'");
    check("hub.reconnecting(1,1); !joined && resumeState.cameras.bob && resumeState.focused==='bob'");
    check("joined=true; restoreView(resumeState); voiceSpace && focused==='bob' && showCamera.bob && feeds.includes('Vbob')");
    check("joined=false; resumeState=null; reconnectDialog.close(); !voiceSpace");
    check("joined=true; hub.callSecurity('ready'); callSecurity==='ready'");
    if(qEnvironmentVariableIsSet("REMOTE_UI_CAPTURE"))window->grabWindow().scaledToWidth(1000).save("encrypted.png");
    check("joined=false; callSecurity==='waiting'");
    check("sessionsDialog.open(); sessionsDialog.visible");
    check("hub.eventData({op:'sessions',items:[{id:'sample1',browser:false,current:true,used:1,expires:2},{id:'sample2',browser:true,current:false,used:2,expires:3}]}); sessionRows.length===2");
    if(qEnvironmentVariableIsSet("REMOTE_UI_CAPTURE"))window->grabWindow().scaledToWidth(1000).save("sessions.png");
    check("sessionsDialog.close(); !sessionsDialog.visible");
    check("camDialog.open(); camDialog.visible");
    check("camDialog.close(); viewer.open(); viewer.visible");
    check("viewer.close(); hub.closeRoom(''); loginPage.visible && historyModel.count===0");
    check("!viewer.contentItem.item && camDialog.visible===false && !mini.cover && !joined && !feeds.length");
    Video video;
    QVideoSink sink;
    video.output(&sink);
    if(video.idle())return 1;
    video.detach(&sink);
    if(!video.idle())return 1;
    VideoFrames ready;
    for(int i=0;i<16;++i){
        QVideoFrame frame(QVideoFrameFormat({128,72},QVideoFrameFormat::Format_YUV420P));
        frame.setStartTime(i);
        if(ready.push(frame)!=(i==0))return 1;
    }
    if(ready.push({}))return 1;
    const auto batch=ready.take();
    if(batch.completed!=17||batch.frame.startTime()!=15||!ready.push({}))return 1;
    Images images;
    {
        QImage photo(256,256,QImage::Format_RGB32);photo.fill(Qt::red);
        QBuffer jpeg;jpeg.open(QIODevice::WriteOnly);
        if(!photo.save(&jpeg,"JPEG"))return 1;
        const auto data=QString::fromLatin1(jpeg.data().toBase64());
        const auto url=bridge.roundAvatar(data);
        if(url.size()>120||!url.startsWith("image://media/rounded-"))return 1;
        const auto first=images.requestImage(url.section('/',3),nullptr,{});
        const auto second=images.requestImage(bridge.roundAvatar(data).section('/',3),nullptr,{});
        if(first.size()!=QSize(192,192)||first.constBits()!=second.constBits()||first.pixelColor(0,0).alpha())return 1;
        if(images.requestImage(bridge.roundBanner(data,120,60,8).section('/',3),nullptr,{}).size()!=QSize(240,120))return 1;
        if(!images.requestImage(bridge.roundAvatar("invalid").section('/',3),nullptr,{}).isNull())return 1;
    }
    images.clear();
    for(int i=0;i<80;i++){
        QImage sample(512,512,QImage::Format_RGB32);sample.fill(i);
        auto path=data.filePath(QString::number(i)+".png");
        if(!sample.save(path))return 1;
        auto id=bridge.imageUrl(QUrl::fromLocalFile(path)).section('/',3);
        if(images.requestImage(id,nullptr,{}).isNull()||Images::bytes()>(48LL<<20))return 1;
    }
    const auto uri=bridge.imageUrl(QUrl("data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="));
    if(images.requestImage(uri.section('/',3),nullptr,{}).isNull())return 1;
    images.clear();
    if(Images::bytes())return 1;
    for(int round=0;round<qEnvironmentVariableIntValue("REMOTE_LOAD_ROUNDS");++round){
        check("connected=true; me='alice'; joined=true; people=[{id:'bob',name:'Bob',voice:true,camera:true}]; voiceSpace=true; viewer.open(); viewer.visible");
        check("viewer.close(); hub.join(false,false); joined=false; hub.closeRoom(''); !feeds.length && !shots.Vbob && !viewer.contentItem.item && !historyModel.count");
        if(round%10==0)engine.collectGarbage();
    }
    check("connected=true; me='alice'; refreshRooms({op:'welcome',uid:'test',profile:{name:'Alice'},rooms:[{id:'one',name:'First?',unread:0},{id:'two',name:'Second',unread:2}]});pendingView==='one'");
    check("roomSkeleton.item && roomSkeleton.visible && !stage.visible");
    if(qEnvironmentVariableIsSet("REMOTE_UI_CAPTURE"))window->grabWindow().scaledToWidth(1000).save("skeleton.png");
    check("applyRoom({serverId:'one',name:'First?',admin:true,history:[]});composer.text='draft';activeId==='one'");
    check("pager.scheduleSearch();const oldSequence=pageSeq;pager.reset();!pageBusy && !pager.accept(oldSequence) && !pager.delay.running");
    check("viewRoom('two');pendingView==='two'");
    check("applyRoom({serverId:'two',name:'Second',history:[]});composer.text===''");
    check("viewRoom('one');pendingView==='one'");
    check("roomSkeleton.item && roomSkeleton.visible && !stage.visible");
    if(qEnvironmentVariableIsSet("REMOTE_UI_CAPTURE"))window->grabWindow().scaledToWidth(1000).save("skeleton.png");
    check("applyRoom({serverId:'one',name:'First?',admin:true,history:[]});composer.text==='draft'");
    check("stage.width>300 && stage.visible");
    check("composer.text='**draft**';replying='abc';hub.loadDraft('test','one').reply==='abc' && !hub.loadDraft('other','one').text && !hub.loadDraft('test','two').text");
    check("clearDraft();!composer.text && !replying && !hub.loadDraft('test','one').text");
    check("composer.text='draft';depth=200;for(let i=40;i<160;i++)addMessage({mid:String(i),time:i,name:'Alice',id:'alice',text:'Row '+i},false,false,true);historyModel.count===120");
    check("followEnd.stop();messages.forceLayout();messages.positionViewAtIndex(0,ListView.Beginning);true");
    check("messages.atYBeginning && messages.itemAtIndex(0)!==null");
    check("appendPage({seq:pageSeq,mode:'before',older:false,history:Array.from({length:40},(_,i)=>({mid:String(i),time:i,name:'Alice',id:'alice',text:'Row '+i}))});historyModel.count===120 && original('40').index===40 && newer");
    check("!followEnd.running && messages.itemAtIndex(40)!==null");
    check("Math.abs(messages.itemAtIndex(40).y-messages.contentY)<3");
    check("appendPage({seq:pageSeq,mode:'after',newer:false,history:[{mid:'119',time:119,id:'alice',name:'Alice'},{mid:'120',time:120,id:'alice',name:'Alice'}]});historyModel.count===120 && original('120').index===119");
    check("storageConfig({mode:'delta',ids:['120','121'],total:2,history:[{id:'alice',name:'Alice',mid:'121',time:121}]});historyModel.count===2 && original('120').index===0");
    check("historyModel.clear();true");
    auto list=window->findChild<QQuickItem*>("userServerList");
    if(!list)return 1;
    auto mouseAt=[&](QEvent::Type type,int y,int x=24){
        const auto pos=list->mapToScene(QPointF(x,y));
        QMouseEvent event(type,pos,window->mapToGlobal(pos),type==QEvent::MouseMove?Qt::NoButton:Qt::LeftButton,
                          type==QEvent::MouseButtonRelease?Qt::NoButton:Qt::LeftButton,Qt::NoModifier);
        QCoreApplication::sendEvent(window,&event);
    };
    mouseAt(QEvent::MouseButtonPress,26);
    mouseAt(QEvent::MouseMove,66);
    mouseAt(QEvent::MouseButtonRelease,66);
    check("rooms[0].id==='two' && hub.roomPrefs('test').order[0]==='two'");
    check("voiceId='two';callPeople=[{id:'bob',name:'Bob',voice:true},{id:'tom',name:'Tom',voice:true},{id:'ann',name:'Ann',voice:true}];joined=true;people=[];roomVoicePeople.length===0 && voicePeople.length===3");
    check("openVoice();serverPrompt.visible && serverPrompt.switching && voiceId==='two'");
    check("serverPrompt.close();joined=false;voiceId='';callPeople=[];serverPrompt.showFor(false);serverPrompt.visible && !serverPrompt.switching && serverPrompt.target==='one'");
    if(qEnvironmentVariableIsSet("REMOTE_UI_CAPTURE"))window->grabWindow().scaledToWidth(1000).save("leave301.png");
    check("serverPrompt.close();!remoteMenu.visible");
    mouseAt(QEvent::MouseButtonPress,-35);
    mouseAt(QEvent::MouseButtonRelease,-35);
    check("remoteMenu.visible");
    if(qEnvironmentVariableIsSet("REMOTE_UI_CAPTURE"))window->grabWindow().scaledToWidth(1000).save("rail301.png");
    mouseAt(QEvent::MouseButtonPress,-27,126);
    mouseAt(QEvent::MouseButtonRelease,-27,126);
    check("joinPanel.visible && !remoteMenu.visible");
    if(qEnvironmentVariableIsSet("REMOTE_UI_CAPTURE"))window->grabWindow().scaledToWidth(1000).save("join.png");
    check("joinPanel.close();adminPanel.open();adminPanel.linked=true;adminPanel.rooms=rooms;adminPanel.selectedId='one';adminPanel.page===2");
    if(qEnvironmentVariableIsSet("REMOTE_UI_CAPTURE"))window->grabWindow().scaledToWidth(1000).save("admin301.png");
    check("adminPanel.close();adminPanel.linked=false;!adminPanel.visible");
    if(qEnvironmentVariableIsSet("REMOTE_UI_CAPTURE"))window->grabWindow().scaledToWidth(1000).save("spaces.png");
    check("openProfile('');mini.visible");
    check("mini.close();soundDialog.serverSettings();soundDialog.serverMode");
    if(qEnvironmentVariableIsSet("REMOTE_UI_CAPTURE"))window->grabWindow().scaledToWidth(1000).save("style3.png");
    check("soundDialog.close();soundDialog.tab='Оформление';soundDialog.open();density=0;serverRail.side===36 && gap===8");
    check("density=2;serverRail.side===44 && gap===16");
    if(qEnvironmentVariableIsSet("REMOTE_UI_CAPTURE"))window->grabWindow().scaledToWidth(1000).save("density.png");
    check("density=1;serverRail.side===40");
    check("soundDialog.close();admin=false;soundDialog.serverSettings();soundDialog.serverTabs.length===1 && soundDialog.tab==='Уведомления'");
    check("soundDialog.close();hub.closeRoom('');!connected");
    check("removeServer(0); servers.length===0 && hub.saved().length===0");
    return failed ? 1 : 0;
}
