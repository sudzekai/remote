#include "app/window.h"
#include <QQmlExpression>
#include <QEventLoop>

int main(int argc, char **argv) {
    CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED);
    QGuiApplication app(argc,argv);
    QTemporaryDir data;
    if (!data.isValid()) return 1;
    Tray tray;
    Bridge bridge(tray,data.path());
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
    check("soundDialog.close(); adminPanel.open(); adminPanel.visible");
    check("adminPanel.close(); connected=true; me='alice'; stage.visible");
    check("people=[{id:'alice',name:'Alice',voice:true},{id:'bob',name:'Bob',voice:false}]; voicePeople.length===1");
    check("openProfile('bob'); mini.visible");
    check("mini.close(); serverDrawer.open(); serverDrawer.visible");
    check("serverDrawer.close(); voiceSpace=true; voiceSpace");
    check("backToChat(); !voiceSpace");
    check("addMessage({id:'alice',name:'Alice',mid:'1',text:'**Hello**'}); historyModel.count===1");
    check("searching=true; searchWords.text='Hello'; messages.count===1");
    check("camDialog.open(); camDialog.visible");
    check("camDialog.close(); viewer.open(); viewer.visible");
    check("viewer.close(); hub.closeRoom(''); loginPage.visible && historyModel.count===0");
    check("removeServer(0); servers.length===0 && hub.saved().length===0");
    return failed ? 1 : 0;
}
