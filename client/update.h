#pragma once
#include <QProcess>
#include <QTemporaryDir>
#include <QCoreApplication>
#include <QFile>
#include <QDir>
#include <QTimer>
#include <memory>

class Updates:public QObject {
    Q_OBJECT
    Q_PROPERTY(QString available READ available NOTIFY changed)
    Q_PROPERTY(QString status READ status NOTIFY changed)
    Q_PROPERTY(QString notes READ notes NOTIFY changed)
    Q_PROPERTY(bool busy READ busy NOTIFY changed)
    Q_PROPERTY(QString version READ version CONSTANT)
    QTimer periodicCheck;
    QProcess job;
    QString next,message,changes;
    bool running=false,installing=false;
    std::unique_ptr<QTemporaryDir> temp;
    QString root=QCoreApplication::applicationDirPath();
    QString helper=root+"/RemoteUpdate.exe";
    void fail(QString text){
        temp.reset();running=false;installing=false;message=text;emit changed();
    }
    void run(bool install){
        if(running)return;
        if(install&&next.isEmpty())return;
        installing=install;running=true;
        QStringList args;
        if(install){
            temp=std::make_unique<QTemporaryDir>();
            if(!temp->isValid()||!QFile::copy(helper,temp->filePath("RemoteUpdate.exe"))){
                fail("Не удалось подготовить обновление");return;
            }
            job.setWorkingDirectory(temp->path());
            args={"prepare",version(),next};
            message="Загрузка и проверка подписи…";
        }else{
            job.setWorkingDirectory(root);
            args={"check",version()};
            message="Проверка обновлений…";
        }
        emit changed();
        job.start(helper,args);
    }
public:
    explicit Updates(bool autoCheck=true){
        connect(&job,&QProcess::errorOccurred,this,[this](QProcess::ProcessError e){
            if(e==QProcess::FailedToStart)fail("Не удалось запустить RemoteUpdate.exe");
        });
        connect(&job,&QProcess::finished,this,[this](int code,QProcess::ExitStatus result){
            QString reply=QString::fromUtf8(job.readAllStandardOutput()).trimmed();
            job.readAllStandardError();
            if(code||result!=QProcess::NormalExit){
                fail(installing?"Ошибка загрузки или проверки подписи. Проверьте обновления снова.":"Не удалось связаться с сервером обновлений Remote");return;
            }
            if(!installing){
                next=reply.section('\n',0,0);changes=reply.section('\n',1);running=false;
                message=next.isEmpty()?"Установлена последняя версия":"Доступна версия "+next;
                emit changed();return;
            }
            auto exe=temp->filePath("RemoteUpdate.exe");
            if(!QProcess::startDetached(exe,{"apply",root,QString::number(QCoreApplication::applicationPid()),next},temp->path())){
                fail("Не удалось запустить установку");return;
            }
            temp->setAutoRemove(false);
            QCoreApplication::exit(0);
        });
        connect(&periodicCheck,&QTimer::timeout,this,&Updates::check);
        periodicCheck.setTimerType(Qt::PreciseTimer);
        if(!autoCheck)return;
        periodicCheck.start(5*60*1000);
        QTimer::singleShot(0,this,&Updates::check);
    }
    ~Updates(){if(job.state()!=QProcess::NotRunning){job.kill();job.waitForFinished();}}
    QString version()const{return QCoreApplication::applicationVersion();}
    QString available()const{return next;}
    QString status()const{return message;}
    QString notes()const{
        QFile file(root+"/CHANGELOG.md");
        if(!file.open(QIODevice::ReadOnly))return changes;
        return (changes.isEmpty()?QString():changes+"\n\n")+QString::fromUtf8(file.readAll());
    }
    bool busy()const{return running;}
    Q_INVOKABLE void check(){run(false);}
    Q_INVOKABLE void install(){run(true);}
signals:
    void changed();
};
