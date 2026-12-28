#pragma once
#include <QByteArray>
#include <QString>
#include <QRegularExpression>

inline QString versionError(const QByteArray &headers){
    QByteArray remote;
    for(const auto &line:headers.split('\n')){
        if(line.toLower().startsWith("x-remote-version:")){
            remote=line.mid(line.indexOf(':')+1).trimmed();
            break;
        }
    }
    const QByteArray local=REMOTE_VERSION;
    static const QRegularExpression valid(R"(^(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})\.(0|[1-9][0-9]{0,5})$)");
    const bool known=valid.match(QString::fromLatin1(remote)).hasMatch();
    if(known&&remote.left(remote.lastIndexOf('.'))==local.left(local.lastIndexOf('.')))return {};
    return QString("Версии несовместимы. Клиент %1, API %2. Обновите клиент или API.").arg(QString::fromLatin1(local),known?QString::fromLatin1(remote):QString("без версии"));
}
