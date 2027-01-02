#include "bridge.h"
#include "crashes.h"
#include <commdlg.h>
#include "images.h"
#include <QBuffer>
#include <QClipboard>
#include <QSaveFile>
#include <QDesktopServices>
#include "markdown.h"
#include "theme.h"

QString Bridge::pick(bool save,QString initial,bool theme) {
    wchar_t path[32768]={};
    initial=QFileInfo(initial).fileName().left(200);
    initial.toWCharArray(path);
    OPENFILENAMEW dialog{};dialog.lStructSize=sizeof(dialog);dialog.hwndOwner=GetActiveWindow();
    if(theme)dialog.lpstrFilter=L"Remote (*.json)\0*.json\0\0";dialog.lpstrFile=path;dialog.nMaxFile=32768;
    dialog.Flags=OFN_NOCHANGEDIR|OFN_PATHMUSTEXIST|(save?OFN_OVERWRITEPROMPT:OFN_FILEMUSTEXIST);
    return (save?GetSaveFileNameW(&dialog):GetOpenFileNameW(&dialog))?QString::fromWCharArray(path):QString();
}

QVariantList Bridge::crashReports(QString remove){return Crashes::list(remove);}

bool Bridge::exportReport(QString text){
    return Crashes::save(pick(true,"Remote-report.json",true),text);
}

void Bridge::copyCode(QString code) {QGuiApplication::clipboard()->setText(code);}

bool Bridge::mentionsMe(const QString &text,const QVariantMap &members,const QString &self) {
    return Chat::mentioned(text,members,self);
}

bool Bridge::openChatLink(QString link) {
    auto url=Chat::safeLink(link);
    return !url.isEmpty()&&QDesktopServices::openUrl(QUrl(url,QUrl::StrictMode));
}

QVariantMap Bridge::customTheme() {return Themes::decode(settings.value("style/custom").toByteArray());}

int Bridge::themeIndex() {return std::clamp(settings.value("style/selected",settings.value("night",true).toBool()?0:1).toInt(),0,4);}

void Bridge::selectTheme(int index,bool dark) {
    settings.setValue("style/selected",index);settings.setValue("night",dark);
}

QVariantMap Bridge::loadTheme() {
    auto name=pick(false,{},true);if(name.isEmpty())return {{"cancel",true}};
    QFile f(name);
    if(!f.open(QIODevice::ReadOnly))return {};
    auto bytes=f.read(16385);
    auto map=Themes::decode(bytes);
    if(!map.isEmpty())settings.setValue("style/custom",bytes);
    return map;
}

bool Bridge::exportTheme(QVariantMap data) {
    auto path=pick(true,"Remote.json",true);
    if(path.isEmpty())return false;
    if(!path.endsWith(".json",Qt::CaseInsensitive))return false;
    QSaveFile file(path);auto bytes=QJsonDocument::fromVariant(data).toJson();
    return file.open(QIODevice::WriteOnly)&&file.write(bytes)==bytes.size()&&file.commit();
}

QString Bridge::roundAvatar(QString data) {
    return Images::roundedUrl(data,192,192,192*.28,false);
}

QString Bridge::roundBanner(QString data,int width,int height,int radius) {
    if(width<1||height<1||width>600||height>300)return {};
    return Images::roundedUrl(data,width*2,height*2,radius*2,true);
}

QVariantMap Bridge::selectImage(bool banner,bool personal) {
    const QSize bounds=banner?QSize(1200,600):QSize(512,512);
    const int limit=(banner&&!personal?384:192)*1024;
    auto name=pick();if(name.isEmpty())return {};
    QImageReader reader(name);reader.setAutoTransform(true);
    QSize size=reader.size();
    if(!size.isValid()||qint64(size.width())*size.height()>80000000)return {{"error","Выберите изображение до 80 Мп"}};
    if(size.width()>bounds.width()||size.height()>bounds.height())reader.setScaledSize(size.scaled(bounds,Qt::KeepAspectRatio));
    auto image=Images::read(reader);
    if(image.isNull())return {{"error","Не удалось открыть изображение"}};
    if(image.width()>bounds.width()||image.height()>bounds.height())image=image.scaled(bounds,Qt::KeepAspectRatio,Qt::SmoothTransformation);
    for(int quality:{87,72,55,40,25}){
        QByteArray jpg;QBuffer b(&jpg);b.open(QIODevice::WriteOnly);
        if(!image.save(&b,"JPEG",quality))break;
        if(jpg.size()<=limit)return {{"data",QString::fromLatin1(jpg.toBase64())}};
    }
    return {{"error","Не удалось сжать изображение"}};
}

QString Bridge::avatar() {
    const auto result=selectImage(false);
    if(!result.contains("data"))return result.value("error").toString();
    send({{"op","avatar"},{"text",result.value("data")}});
    return "Загрузка…";
}
