#include "app/window.h"
#include "app/crashes.h"

int main(int argc,char **argv){
    CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED);
    qputenv("QML_DISABLE_DISK_CACHE","1");
    QGuiApplication app(argc,argv);
    Crashes::install(&app);
    app.setWindowIcon(QIcon(":/remote.png"));
    app.setApplicationName("Remote");
    Tray tray;
    if(!tray.initialize())return 0;
    Bridge bridge(tray,app.applicationDirPath()+"/Data");
    AdminLink control;
    app.setApplicationVersion(REMOTE_VERSION);
    Updates updates;
    ClientRules rules;
    QQmlApplicationEngine engine;
    auto window = loadWindow(engine,bridge,rules,updates,control);
    if(!window)return 1;
    tray.attach(window);
    return app.exec();
}
