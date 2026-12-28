#pragma once
#include <QImage>
#include <QStringList>
#include <functional>
#include <thread>
#include <vector>

class Capture {
    struct Source {void *id;bool screen;QString name;unsigned long pid;};
    std::vector<Source> items;
    std::jthread worker;
public:
    QStringList sources();
    bool start(int index,int fps,std::function<void(QImage)> frame,std::function<void(QString)> error);
    void stop(){if(worker.joinable()){worker.request_stop();worker.join();}}
    ~Capture(){stop();}
};
