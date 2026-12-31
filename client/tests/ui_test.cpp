#include "app/window.h"
#include "app/crashes.h"
#include <QQmlExpression>
#include <QEventLoop>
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
    QString room;
    int welcomes=0,retries=0;
    bool restored=false,offline=false;
    QObject scope;
    QObject::connect(&bridge,&Bridge::eventData,&scope,[&](QVariantMap data){
        if(data["op"]!="welcome")return;
        room=data["serverId"].toString();
        restored=data["restored"].toBool();
        if(data["remembered"].toBool()&&!data.contains("tokens"))++welcomes;
    });
    QObject::connect(&bridge,&Bridge::reconnecting,&scope,[&](int,int){++retries;});
    QObject::connect(&bridge,&Bridge::offline,&scope,[&](QString why){offline=true;if(!why.isEmpty())qWarning()<<why;});
    auto wait=[](auto ready){
        QElapsedTimer timer;timer.start();
        while(!ready()&&timer.elapsed()<7000)QCoreApplication::processEvents(QEventLoop::AllEvents,20);
        return ready();
    };
    bridge.login(address,{},{{"op","login"},{"login","user"},{"password","previous"}},true);
    if(!wait([&]{return welcomes==1;}))return false;
    auto socket=bridge.findChild<QSslSocket*>();
    if(!socket)return false;
    socket->abort();
    if(!wait([&]{return welcomes==2;})||!restored||retries!=1)return false;
    bridge.closeRoom({});
    bridge.login(address,{},{{"op","login"},{"login","user"},{"serverId",room}},true);
    if(!wait([&]{return welcomes==3;}))return false;
    QTemporaryDir second;
    if(!second.isValid())return false;
    Tray tray2;
    Bridge peer(tray2,second.path());
    bool logged=false;
    int a=0,b=0;
    QObject::connect(&peer,&Bridge::eventData,&scope,[&](QVariantMap data){
        if(data["op"]=="welcome")logged=true;
    });
    QObject::connect(&bridge,&Bridge::callSecurity,&scope,[&](QString status){if(status=="ready")++a;});
    QObject::connect(&peer,&Bridge::callSecurity,&scope,[&](QString status){if(status=="ready")++b;});
    peer.login(address,{},{{"op","login"},{"login","remote_owner"},{"password","previous"}},false);
    if(!wait([&]{return logged;})){qWarning()<<"peer login";return false;}
    auto code=bridge.newCallCode();
    if(!bridge.useCallCode(code)||!bridge.join(true,true)||!wait([&]{return a==1;})){qWarning()<<"first voice";return false;}
    if(!peer.useCallCode(code)||!peer.join(true,true)||!wait([&]{return a==2&&b==1;})){qWarning()<<"second voice"<<a<<b;return false;}
    peer.join(false,false);
    if(!wait([&]{return a==3;})){qWarning()<<"leave";return false;}
    bridge.join(false,false);
    peer.logout();
    offline=false;
    bridge.logout();
    return wait([&]{return offline;})&&!bridge.stored(address,{},"user",ClientRules::accountScope(room,{}));
}

int main(int argc, char **argv) {
    CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED);
    QGuiApplication app(argc,argv);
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
    AdminLink control;
    Updates updates(false);
    ClientRules rules;
    QQmlApplicationEngine engine;
    bool failed = false;
    QObject::connect(&engine,&QQmlEngine::warnings,[&](const QList<QQmlError> &errors){
        if (!errors.empty()) failed = true;
    });
    auto window = loadWindow(engine,bridge,rules,updates,control);
    if (!window) return 1;
    auto check = [&](QString script) {
        qInfo() << script;
        QQmlExpression expr(qmlContext(window),window,script);
        if (!expr.evaluate().toBool() || expr.hasError()) {
            qCritical() << script << expr.error();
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
    check("rules.liveFeeds([{id:'b',screen:true,camera:true},{id:'a',camera:true}],'a','b',false,{}).join()==='Vb'");
    check("rules.liveFeeds([{id:'b',screen:true,camera:true},{id:'c',camera:true}],'a','b',true,{b:true}).join()==='Cb'");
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
    check("hub.reconnecting(1,1); !joined && resumeState.cameras.bob && resumeState.focused==='bob'");
    check("joined=true; restoreView(resumeState); voiceSpace && focused==='bob' && showCamera.bob && feeds.includes('Vbob')");
    check("joined=false; resumeState=null; reconnectDialog.close(); !voiceSpace");
    check("people=[{id:'bob',name:'Bob',voice:true}]; toggleJoin(); encryptionDialog.visible && !joined");
    check("codeInput.text=hub.newCallCode(); codeInput.text.length===32 && enterCall.enabled");
    if(qEnvironmentVariableIsSet("REMOTE_UI_CAPTURE"))window->grabWindow().scaledToWidth(1000).save("encrypted.png");
    check("encryptionDialog.close(); !joined && !hub.useCallCode('bad')");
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
    Images images;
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
    check("removeServer(0); servers.length===0 && hub.saved().length===0");
    return failed ? 1 : 0;
}
