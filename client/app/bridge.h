#pragma once
#include <QElapsedTimer>
#define NOMINMAX
#include <windows.h>
#include <QImage>
#include "posters.h"
#include <QDateTime>
#include <QTemporaryDir>
#include <QCryptographicHash>
#include <QJsonArray>
#include "audio.h"
#include "rtc.h"
#include "tray.h"
#include "video.h"
#include <QGuiApplication>
#include <QQuickWindow>
#include <QScreen>
#include <QSslSocket>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSettings>
#include <QTimer>
#include <QDir>
#include <QFile>

#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QTemporaryFile>
#include <QThreadPool>
#include <QPointer>
class Bridge : public QObject {
    Q_OBJECT

    // Control channel
    QSslSocket *socket=nullptr;
    QTimer heartbeat,deadline;QElapsedTimer pingTime;
    QByteArray input,auth;
    QString host;
    bool upgraded=false,joined=false;
    QSettings settings;
    QSettings accounts;

    // Attachment queue
    QString cacheScope,accessToken;
    Posters posters{[this](QString id,QString jpg){emit posterReady(id,jpg);}};
    QNetworkAccessManager net;
    QTemporaryDir scratch;
    QThreadPool preparation;
    struct Transfer {
        QString server;
        QString id,key,path,name,kind,state="queued",error,digest;
        bool original=false,down=false;
        qint64 size=0,done=0;
        QPointer<QNetworkReply> reply;
        std::unique_ptr<QFile> sink;
        QString partial;
        qint64 stamp=0;
        bool probe=false;
        int retries=0;
        QElapsedTimer lastUpdate;
        QCryptographicHash hash{QCryptographicHash::Sha256};
        QVariantMap data()const{
            return {{"id",id},{"key",key},{"name",name},{"kind",kind},{"state",state},{"error",error},
                {"original",original},{"size",size},{"done",done},{"url",!path.isEmpty()&&(!down||state=="ready")?QUrl::fromLocalFile(path).toString():QString()}};
        }
    };
    using Job=std::shared_ptr<Transfer>;
    QList<Job> drafts,downloads;
    qint64 fileLimit=100LL<<20;
    static QString uuid();
    static QString destination();
    QNetworkRequest request(QString id,QString server);
    void changed(Job j={});
    void fail(Job j,QString e);
    void stopJob(Job j,bool discard);
    void resetTransfers();
    static QString cleanName(QString name);
    QString indexKey(Job j);
    bool existing(Job j);
    void downloaded(Job j);
    void drain(Job j);
    void finishDownload(Job j);
    void pump(bool down);
    void prepare(Job j,QImage clipboard={},bool resume=false);
    QByteArray lastQueue;
    bool loadingQueue=false;
    QString queueKey() const;
    QString queueFolder() const;
    void saveQueue();
    void restoreQueue();
    void pauseJob(Job j);
    void attach(QString path,QImage img={});

    QTimer keyPoll;
    int keys[3]={};bool held[3]={};
    void configureKeys();
    Tray &tray;
    QString pendingKey,currentKey,loginAddress,loginTls,loginName;
    QTimer retry,renew;
    QString roomId,refreshToken,viewId,callId;
    QHash<QString,QByteArray> pendingDevices;
    QByteArray signingSeed();
    bool checkDevices(const QJsonObject &members);
    int attempts=0;
    bool restoring=false,signingOut=false;
    void releaseConnection();
    void interrupted(QString reason);
    void resumeSession();
    bool tokens(QJsonObject pair);
    void pauseTransfers();
    QString pick(bool save=false,QString initial={},bool theme=false);
    bool rememberAccount=false;
    static QString accountKey(QString address,QString tls,QString login,QString room);
    static QByteArray protect(QByteArray data,const QString &key,bool encrypt);

    // Media devices and playback
    Audio audio{settings};
    Audio alerts{settings};
    QTimer endAlert;
    Audio preview{settings}; // Local output only. Never connected to the transport.
    QMediaDevices mediaDevices;
    QList<QAudioDevice> inputs=QMediaDevices::audioInputs(),outputs=QMediaDevices::audioOutputs();
    int savedDevice(bool out)const;
    bool awake=false;
    Video video,webcam;
    RtcTransport rtc;
    QThreadPool previews;
    int previewGeneration=0;
    std::map<QString,std::unique_ptr<Video>> remoteVideo;
    QSet<QString> streams;
    QString user;
    int portNumber=443;
    void receiveMedia(const QByteArray &line);
    void acceptSession(QJsonObject &obj);
    void updateMedia(QJsonObject &obj);
    void read();
public:
    ~Bridge() override;
    Q_INVOKABLE qint64 monotonicMs() const;
    Q_INVOKABLE void keepAwake(bool enable);
    explicit Bridge(Tray &controller, const QString &dataDir);
    Q_INVOKABLE QVariantList crashReports(QString remove);
    Q_INVOKABLE bool exportReport(QString text);
    Q_INVOKABLE void copyCode(QString code);
    Q_INVOKABLE bool mentionsMe(const QString &text,const QVariantMap &members,const QString &self);
    Q_INVOKABLE bool openChatLink(QString link);
    Q_INVOKABLE QVariantMap loadDraft(QString uid,QString server);
    Q_INVOKABLE void storeDraft(QString uid,QString server,QString text,QString reply);
    Q_INVOKABLE QVariantMap cameraLayout(QString viewer,QString publisher) const;
    Q_INVOKABLE void saveCameraLayout(QString viewer,QString publisher,QVariantMap layout);
    Q_INVOKABLE QVariantMap roomPrefs(QString uid) const {return settings.value("spaces/"+uid).toMap();}
    Q_INVOKABLE void storeRooms(QString uid,QString last,QStringList order) {
        if(!uid.isEmpty())settings.setValue("spaces/"+uid,QVariantMap{{"last",last},{"order",order}});
    }
    Q_INVOKABLE QVariantList saved() const;
    Q_INVOKABLE bool stored(QString address,QString tls,QString login,QString room);
    Q_INVOKABLE void forget(QString address,QString tls,QString login,QString room);
    Q_INVOKABLE QVariantMap customTheme();
    Q_INVOKABLE int themeIndex();
    Q_INVOKABLE void selectTheme(int index,bool dark);
    Q_INVOKABLE QVariantMap loadTheme();
    Q_INVOKABLE bool exportTheme(QVariantMap data);
    Q_INVOKABLE void save(QVariantList servers);
    Q_INVOKABLE void logout();
    Q_INVOKABLE void recoverMedia();
    Q_INVOKABLE void closeRoom(QString why);
    Q_INVOKABLE void login(QString address,QString tls,QVariantMap credentials,bool remember);
    void openSocket(QString destination,int port);
    Q_INVOKABLE void passwordChange(QString id,QString old,QString password);
    Q_INVOKABLE void attachUrls(QVariantList urls);
    Q_INVOKABLE void sendFile();
    Q_INVOKABLE bool pasteAttachment();
    Q_INVOKABLE void draftAction(QString id,QString action);
    Q_INVOKABLE void batchResult(bool ok);
    Q_INVOKABLE QVariantList messageFiles(QVariantMap message);
    Q_INVOKABLE void fetchFile(QVariantMap f,QString action);
    Q_INVOKABLE void openDownloads();
    Q_INVOKABLE void previewCue(int event);
    Q_INVOKABLE void micFeedback(bool muted);
    Q_INVOKABLE void messageSound(bool mention);
    Q_INVOKABLE QStringList speakers()const;
    Q_INVOKABLE void option(QString key,int value);
    Q_INVOKABLE void notifications(int mode);
    Q_INVOKABLE QString roundAvatar(QString data);
    Q_INVOKABLE QString roundBanner(QString data,int width,int height,int radius);
    static QString roundedImage(const QString &data,int width,int height,qreal radius,QSize bounds);
    Q_INVOKABLE QVariantMap selectImage(bool banner,bool personal=false);
    Q_INVOKABLE QString avatar();
    Q_INVOKABLE void send(QVariantMap data);
    static QString screenKey(QScreen *display);
    Q_INVOKABLE QVariantList displays()const;
    Q_INVOKABLE QString overlayDisplay()const;
    Q_INVOKABLE void chooseDisplay(QString key);
    Q_INVOKABLE void keepOverlay(QWindow *window,int edge,int offset,bool overlay);
    Q_INVOKABLE void requestFrame(QString key);
    Q_INVOKABLE int screenVolume(QString id);
    Q_INVOKABLE void screenGain(QString id,int value);
    Q_INVOKABLE QString imageUrl(const QUrl &url)const{
        if(url.isEmpty())return {};
        return "image://media/"+QString::fromLatin1(url.toEncoded().toBase64(QByteArray::Base64UrlEncoding|QByteArray::OmitTrailingEquals));
    }
    Q_INVOKABLE QString posterFor(QString id,QUrl url){return posters.get(id,url);}
    Q_INVOKABLE void detachSink(QVideoSink *sink);
    Q_INVOKABLE void attach(QString key,QVideoSink *sink);
    Q_INVOKABLE QStringList cameras();
    Q_INVOKABLE bool startCamera(int index);
    Q_INVOKABLE void stopCamera();
    Q_INVOKABLE void cancelPreviews();
    Q_INVOKABLE QVariantList sources();
    Q_INVOKABLE void previewSource(int index);
    Q_INVOKABLE int sound(QString key,int fallback);
    Q_INVOKABLE int deviceIndex(bool out);
    Q_INVOKABLE QStringList devices(bool out);
    Q_INVOKABLE bool chooseDevice(bool out,int index);
    Q_INVOKABLE void levels(int gain,int db);
    Q_INVOKABLE void noise(bool enabled);
    Q_INVOKABLE bool muted(QString id);
    Q_INVOKABLE void muteUser(QString id,bool on);
    Q_INVOKABLE int volume(QString id);
    Q_INVOKABLE void setVolume(QString id,int value);
    Q_INVOKABLE void master(int value);
    Q_INVOKABLE bool testMic(QString device,bool rn);
    Q_INVOKABLE bool testNoise(bool on);
    Q_INVOKABLE float testLevel();
    Q_INVOKABLE void stopTest();
    Q_INVOKABLE QString inputId(int index);
    Q_INVOKABLE bool isKrisp(int index);
    Q_INVOKABLE void deafen(bool muted);
    Q_INVOKABLE bool join(bool on,bool mutedOutput);
    Q_INVOKABLE bool resumeCall(QString server,bool mutedOutput) {
        const auto active=viewId;
        viewId=server;
        const bool ok=join(true,mutedOutput);
        viewId=active;
        return ok;
    }
    Q_INVOKABLE bool mic(bool on,QString device,bool rn);
    Q_INVOKABLE bool share(int source,int height,int fps,bool sound);
    Q_INVOKABLE void stopShare();
signals:
    void displaysChanged();
    void sourcePreview(int index,QString image);
    void callSecurity(QString state);
    void mediaFailed();
    void devicesChanged(bool output,bool ok);
    void screenLevelChanged(QString id,int value);
    void shortcut(int index,bool down);
    void draftsChanged(QVariantList items);
    void downloadChanged(QString id,QVariantMap item);
    void latency(int ms);
    void snapshot(QString key,QString image,QString blur);
    void posterReady(QString id,QString jpeg);
    void eventData(QVariantMap data);
    void offline(QString why);
    void reconnecting(int attempt,int delay);
    void note(QString text);
    void stats(QString text);
    void ended();
    void cameraEnded();
};
