#pragma once
#include <windows.h>
#include <psapi.h>
#include <QDir>
#include <QCoreApplication>
#include <QDateTime>
#include <QFile>
#include <QSaveFile>
#include <QJsonDocument>
#include <QRegularExpression>
#include <QTimer>
#include <QVariantList>
#include <atomic>
#include <csignal>
#include <exception>

// Only fixed event names and numbers cross the exception boundary.
namespace Crashes {
inline wchar_t output[32768]{};
inline std::atomic<unsigned long long> rss{},peak{},privateBytes{},sampled{};
inline std::atomic<unsigned> next{};
inline std::atomic<const char*> journal[16]{};
inline std::atomic_flag writing{};
inline char buffer[8192];
enum Event {Start,Connected,Disconnected,Joined,Left,Camera,Share,MediaFailure,Warning,Error};
inline void event(Event e){
    static constexpr const char *names[]={"start","connected","disconnected","voice-on","voice-off","camera","share","media-error","warning","error"};
    journal[next.fetch_add(1)%16]=names[e];
}
inline void sample(){
    PROCESS_MEMORY_COUNTERS_EX info{};
    if(GetProcessMemoryInfo(GetCurrentProcess(),reinterpret_cast<PROCESS_MEMORY_COUNTERS*>(&info),sizeof(info))){
        rss=info.WorkingSetSize;peak=info.PeakWorkingSetSize;privateBytes=info.PrivateUsage;
        sampled=GetTickCount64();
    }
}
inline void record(DWORD code,void *fault=nullptr){
    if(writing.test_and_set())return;
    SYSTEMTIME t;GetSystemTime(&t);
    void *frames[32]{};
    auto count=CaptureStackBackTrace(1,32,frames,nullptr);
    auto offset=[](void *pc){
        MEMORY_BASIC_INFORMATION memory{};
        if(!pc||!VirtualQuery(pc,&memory,sizeof(memory))||memory.Type!=MEM_IMAGE)return 0ULL;
        return static_cast<unsigned long long>(reinterpret_cast<uintptr_t>(pc)-reinterpret_cast<uintptr_t>(memory.AllocationBase));
    };
    int n=snprintf(buffer,sizeof(buffer),
        "{\"version\":\"" REMOTE_VERSION "\",\"environment\":\"Windows x64, Qt " QT_VERSION_STR "\","
        "\"time\":\"%04u-%02u-%02uT%02u:%02u:%02uZ\",\"failure\":\"0x%08lX\",\"faultOffset\":%llu,"
        "\"workingSet\":%llu,\"peakWorkingSet\":%llu,\"privateBytes\":%llu,\"sampleAgeMs\":%llu,\"events\":[",
        t.wYear,t.wMonth,t.wDay,t.wHour,t.wMinute,t.wSecond,code,offset(fault),
        rss.load(),peak.load(),privateBytes.load(),GetTickCount64()-sampled.load());
    const unsigned end=next.load();
    bool first=true;
    for(unsigned i=end>16?end-16:0;i<end;i++){
        if(auto name=journal[i%16].load()){
            n+=snprintf(buffer+n,sizeof(buffer)-n,"%s\"%s\"",first?"":",",name);
            first=false;
        }
    }
    n+=snprintf(buffer+n,sizeof(buffer)-n,"],\"stackOffsets\":[");
    for(unsigned i=0;i<count;i++)n+=snprintf(buffer+n,sizeof(buffer)-n,"%s%llu",i?",":"",offset(frames[i]));
    n+=snprintf(buffer+n,sizeof(buffer)-n,"]}");
    HANDLE file=CreateFileW(output,GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr);
    if(file!=INVALID_HANDLE_VALUE){
        DWORD bytes;
        WriteFile(file,buffer,n,&bytes,nullptr);
        FlushFileBuffers(file);CloseHandle(file);
    }
}
inline LONG WINAPI filter(EXCEPTION_POINTERS *p){
    record(p->ExceptionRecord->ExceptionCode,p->ExceptionRecord->ExceptionAddress);
    return EXCEPTION_CONTINUE_SEARCH;
}
inline QString root;
inline QString directory(){return root.isEmpty()?QCoreApplication::applicationDirPath()+"/Data/Reports":root;}
inline QVariantList list(QString remove={}){
    QDir dir(directory());
    QVariantList result;
    const auto cutoff=QDateTime::currentDateTimeUtc().addDays(-14);
    static const QRegularExpression valid("^client-[0-9]{13}-[0-9]+\\.json$");
    for(auto &item:dir.entryInfoList({"client-*.json"},QDir::Files|QDir::NoSymLinks,QDir::Time)){
        auto name=item.fileName();
        if(!valid.match(name).hasMatch())continue;
        if(name==remove||item.lastModified()<cutoff||result.size()>=10){
            if(dir.remove(name))continue;
        }
        QFile file(item.filePath());
        if(item.size()>32768||!file.open(QIODevice::ReadOnly))continue;
        auto json=QJsonDocument::fromJson(file.readAll());
        if(json.isObject())result.append(QVariantMap{{"id",name},{"text",QString::fromUtf8(json.toJson())}});
    }
    return result;
}
inline bool save(const QString &path,const QString &text){
    const auto data=QJsonDocument::fromJson(text.toUtf8());
    if(!data.isObject()||!path.endsWith(".json",Qt::CaseInsensitive))return false;
    QSaveFile file(path);
    auto bytes=data.toJson();
    return file.open(QIODevice::WriteOnly)&&file.write(bytes)==bytes.size()&&file.commit();
}
inline QtMessageHandler previous=nullptr;
inline void logEvent(QtMsgType type,const QMessageLogContext &context,const QString &message){
    if(type==QtWarningMsg)event(Warning);
    if(type==QtCriticalMsg||type==QtFatalMsg)event(Error);
    if(previous)previous(type,context,message);
}
inline void install(QObject *owner){
    QDir().mkpath(directory());
    list();
    auto path=QDir::toNativeSeparators(directory()+QString("/client-%1-%2.json").arg(QDateTime::currentMSecsSinceEpoch()).arg(GetCurrentProcessId()));
    if(path.size()>=32767)return;
    path.toWCharArray(output);
    event(Start);sample();
    SetUnhandledExceptionFilter(filter);
    std::set_terminate([]{record(0xE06D7363);std::abort();});
    std::signal(SIGABRT,[](int){record(0x40000015);});
    previous=qInstallMessageHandler(logEvent);
    auto *timer=new QTimer(owner);
    QObject::connect(timer,&QTimer::timeout,owner,[]{sample();});
    timer->start(10000);
    auto *prune=new QTimer(owner);
    QObject::connect(prune,&QTimer::timeout,owner,[]{list();});
    prune->start(3600000);
}
}
