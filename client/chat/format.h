#pragma once
#include "markdown.h"
#include <QTextLayout>
#include <QTextCharFormat>

namespace Chat::Format {
constexpr int Spoil=QTextFormat::UserProperty+1,Badge=Spoil+1;
struct Ink {
    QColor text,dim,line,accent,positive,negative;
    QFont base{"Segoe UI"},mono{"Consolas"};
    explicit Ink(const QVariantMap &p){
        auto get=[&](QString k){return p.value(k).value<QColor>();};
        text=get("ink");dim=get("dim");line=get("line");accent=get("accent");
        positive=get("positive");negative=get("negative");
        base.setPixelSize(14);mono.setPixelSize(14);
    }
};
QColor alpha(QColor c,qreal a);
struct Rich {
    QString text;
    QList<QTextLayout::FormatRange> spans;
    void add(QString s,const QTextCharFormat &style){
        if(s.isEmpty())return;
        if(!spans.empty()&&spans.back().format==style)spans.back().length+=s.size();
        else spans.append({int(text.size()),int(s.size()),style});
        text+=s;
    }
};
QString raw(const Node &n);
void math(Rich &r,QString t,QTextCharFormat f);
Rich highlight(const Node &n,const Ink &ink);
}
