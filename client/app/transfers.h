#pragma once
#include <QCache>
#include <QCryptographicHash>
#include <utility>
#include <QNetworkReply>
#include <QPointer>
#include <QVariantMap>
#include <memory>

class TransferQueue {
public:
    struct Transfer {
        QString server;
        QString id,key,path,name,kind,state="queued",error,digest;
        bool original=false,down=false;
        qint64 size=0,done=0;
        QPointer<QNetworkReply> reply;
        QByteArray block;
        int generation=0;
        QString partial;
        qint64 stamp=0;
        bool probe=false;
        int retries=0;
        std::shared_ptr<QCryptographicHash> hash;
        void cancelWork(){
            ++generation;hash.reset();block.clear();
        }
        QVariantMap data()const{
            return {{"id",id},{"key",key},{"name",name},{"kind",kind},{"state",state},{"error",error},
                {"original",original},{"size",size},{"done",done},{"url",!path.isEmpty()&&(!down||state=="ready")?QUrl::fromLocalFile(path).toString():QString()}};
        }
    };
    using Job=std::shared_ptr<Transfer>;
    QList<Job> drafts,downloads;

    QHash<QString,qint64> limits;
    QCache<QString,QVariantMap> recent{128};

    bool accepts(const Job &job) const {
        // Restored jobs can start before the first room snapshot. The API checks its quota.
        return job->size>0 && job->size<=limits.value(job->server,1024LL<<20);
    }
    void complete(const Job &job) {
        downloads.removeOne(job);
        recent.insert(job->server+"/"+job->id,new QVariantMap(job->data()));
    }
    void clear() {
        drafts.clear();downloads.clear();limits.clear();recent.clear();
    }
};
