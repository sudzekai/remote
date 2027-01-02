#pragma once
#include <QObject>
#include <QVariant>

class ClientRules final : public QObject {
    Q_OBJECT
public:
    Q_INVOKABLE QStringList liveFeeds(QVariantList members, QString self, QString focus,
                                      bool fullscreen, QVariantMap cameraPreference, bool overlay) const;
    Q_INVOKABLE QVariantMap resolveServer(QVariantList servers, int current, QString address,
                                          QString tls, QString room, QVariantMap event) const;
    Q_INVOKABLE bool matches(QString uid, QString author, QString text, QString sender, QString query) const;
    Q_INVOKABLE QVariantList sortedFiles(QVariantList files, int order, bool duplicates) const;
    Q_INVOKABLE static QString accountScope(QString serverId, QString room);
    static QString attachmentKind(const QString &path);
    static QVariantList attachments(const QVariantMap &message);
};
