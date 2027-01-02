#include "rules.h"
#include <QFileInfo>
#include <QRegularExpression>
#include <QSet>
#include <algorithm>

namespace {
QSet<QString> words(const QString &input) {
    static const QRegularExpression token(R"([\p{L}\p{N}_]+)");
    QSet<QString> result;
    auto it = token.globalMatch(input.toLower());
    while (it.hasNext()) result.insert(it.next().captured());
    return result;
}
}

bool ClientRules::matches(QString uid, QString author, QString text, QString sender, QString query) const {
    sender = sender.trimmed().toLower();
    if (sender.startsWith('@')) sender.remove(0, 1);
    if (!sender.isEmpty() && uid.toLower() != sender && author.toLower() != sender) return false;
    const auto terms = words(query);
    return terms.isEmpty() || words(text).contains(terms);
}

QVariantList ClientRules::sortedFiles(QVariantList files, int order, bool duplicates) const {
    if (duplicates) {
        QHash<QString,int> counts;
        for (const auto &row : files) {
            const auto digest = row.toMap().value("digest").toString();
            if (!digest.isEmpty()) ++counts[digest];
        }
        files.removeIf([&](const QVariant &row) {
            return counts.value(row.toMap().value("digest").toString()) < 2;
        });
    }
    std::stable_sort(files.begin(), files.end(), [order](const QVariant &x, const QVariant &y) {
        const auto a = x.toMap(), b = y.toMap();
        if (order == 2) return a.value("id").toString().localeAwareCompare(b.value("id").toString()) < 0;
        const QString key = order == 0 ? "time" : "size";
        return a.value(key).toLongLong() > b.value(key).toLongLong();
    });
    return files;
}

QString ClientRules::accountScope(QString serverId, QString room) {
    return serverId.isEmpty() ? room : "remote-server-id:" + serverId + ":saved-account-version-2";
}

QString ClientRules::attachmentKind(const QString &path) {
    const auto suffix = QFileInfo(path).suffix().toLower();
    static const QSet<QString> images{"jpeg","jpg","png","bmp","webp","gif"};
    static const QSet<QString> videos{"mp4","mov","mkv","webm","avi","m4v"};
    static const QSet<QString> sounds{"mp3","ogg","wav","aac","flac","m4a","opus"};
    if (images.contains(suffix)) return "image";
    if (videos.contains(suffix)) return "video";
    if (sounds.contains(suffix)) return "audio";
    return "file";
}

QVariantList ClientRules::attachments(const QVariantMap &message) {
    auto files = message.value("attachments").toList();
    // Existing histories can store a single attachment directly on the message.
    if (!message.contains("attachments") && !message.value("file").toString().isEmpty())
        files.append(QVariantMap{{"file",message.value("file")},{"filename",message.value("filename")},
                                 {"size",message.value("size")},{"removed",message.value("removed").toBool()}});
    for (auto &item : files) {
        auto file = item.toMap();
        if (file.value("kind").toString().isEmpty())
            file["kind"] = attachmentKind(file.value("filename").toString());
        item = file;
    }
    return files;
}

QStringList ClientRules::liveFeeds(QVariantList members, QString self, QString focus,
                                   bool fullscreen, QVariantMap cameraPreference, bool overlay) const {
    QStringList live;
    for (const auto &item : members) {
        const auto member = item.toMap();
        const auto id = member.value("id").toString();
        if (id == self || (fullscreen && id != focus)) continue;
        const bool camera = member.value("camera").toBool();
        if (member.value("screen").toBool() && !(camera && cameraPreference.value(id).toBool())) {
            if (id == focus) {
                live.append("V"+id);
                if (camera && overlay) live.append("C"+id);
            }
        } else if (camera) {
            live.append("C"+id);
        }
    }
    return live;
}

QVariantMap ClientRules::resolveServer(QVariantList servers, int current, QString address,
                                       QString tls, QString room, QVariantMap event) const {
    address = address.trimmed();
    tls = tls.trimmed();
    const auto sid = event.value("serverId").toString();
    const auto name = event.value("name").toString();
    int index = servers.size();
    for (int i = 0; i < servers.size(); ++i) {
        const auto row = servers[i].toMap();
        if (row.value("addr") != address || row.value("tls").toString() != tls) continue;
        const auto oldId = row.value("sid").toString();
        if ((!sid.isEmpty() && !oldId.isEmpty()) ? sid == oldId : row.value("room") == name) {
            index = i;
            break;
        }
        if (i == current && row.value("room").toString() == room.trimmed()) index = i;
    }
    auto row = servers.value(index).toMap();
    const auto oldId = row.value("sid").toString();
    const bool preserveLogin = event.value("op") == "serverInfo" && oldId.isEmpty()
                               && !row.value("user").toString().isEmpty();
    if (!preserveLogin) {
        if (index == servers.size() || (!sid.isEmpty() && oldId != sid && event.value("op") != "welcome")) {
            row["user"] = QString();
            row["autoLogin"] = false;
            row["last"] = false;
        }
        row["sid"] = sid;
        row["room"] = name;
    }
    row["addr"] = address;
    row["tls"] = tls;
    row["name"] = name;
    if (event.contains("icon") && !event.value("icon").isNull()) row["icon"] = event.value("icon");
    if (index == servers.size()) servers.append(row);
    else servers[index] = row;
    return {{"servers",servers},{"selected",index}};
}
