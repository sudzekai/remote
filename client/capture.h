#pragma once
#include <QImage>
#include <QVariantList>
#include <functional>
#include <thread>
#include <vector>

class Capture {
    struct Source {void *id;bool screen;QString name;unsigned long pid;};
    std::vector<Source> items;
    std::jthread worker;
public:
    QVariantList sources();
    std::function<QImage()> preview(int index) const;
    unsigned long soundProcess(int index)const{return items.at(index).pid;}
    bool start(int index,int fps,std::function<void(QImage)> frame,std::function<void(QString)> error);
    void stop(){if(worker.joinable()){worker.request_stop();worker.join();}}
    ~Capture(){stop();}
};
