#pragma once
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QVariantMap>
namespace Themes {
inline QVariantMap decode(QByteArray bytes){
    if(bytes.size()>16384)return {};
    const auto json=QJsonDocument::fromJson(bytes).object();
    const auto name=json["name"].toString();
    if(json.size()!=3||!json["dark"].isBool()||name.trimmed().isEmpty()||name.size()>32||
       name.contains(QRegularExpression("[\\x00-\\x1f<>]")))return {};
    const auto colors=json["colors"].toObject();
    const QStringList keys={"background","surface","input","hover","tint","positive","negative","ink","dim","accent","line","brand"};
    static const QRegularExpression rgb("\\A#[a-fA-F0-9]{6}\\z");
    if(colors.size()!=keys.size())return {};
    for(const auto &key:keys)if(!rgb.match(colors[key].toString()).hasMatch())return {};
    if(colors["ink"].toString().compare(colors["surface"].toString(),Qt::CaseInsensitive)==0)return {};
    return json.toVariantMap();
}
}
