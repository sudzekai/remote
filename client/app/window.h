#pragma once
#include "bridge.h"
#include "images.h"
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QIcon>
#include "rules.h"
#include "update.h"
#include "admin.h"
#include "chatview.h"

inline QQuickWindow *loadWindow(QQmlApplicationEngine &engine, Bridge &bridge, ClientRules &rules,
                                Updates &updates, AdminLink &control) {
    QImageReader::setAllocationLimit(128);
    auto images=new Images;
    engine.addImageProvider("media",images);
    QObject::connect(&bridge,&Bridge::offline,&engine,[images]{images->clear();});
    qmlRegisterType<Chat::ChatView>("Remote.Chat",1,0,"ChatMarkdown");
    engine.rootContext()->setContextProperty("rules",&rules);
    engine.rootContext()->setContextProperty("updates",&updates);
    engine.rootContext()->setContextProperty("hub",&bridge);
    engine.rootContext()->setContextProperty("controlApi",&control);
    engine.load(QUrl("qrc:/Main.qml"));
    return engine.rootObjects().isEmpty() ? nullptr : qobject_cast<QQuickWindow*>(engine.rootObjects().first());
}
