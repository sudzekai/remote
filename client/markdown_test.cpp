#include "chatview.h"
#include <QGuiApplication>
#include <QElapsedTimer>
#include <QFile>
#include <QPainter>
#include <QMouseEvent>
#include <cstdio>

using namespace Chat;
#define CHECK(x) do{ if(!(x)){fprintf(stderr,"FAIL %d: %s\n",__LINE__,#x);return 1;} }while(false)
static int count(const Node &n,Kind kind){
    int result=n.kind==kind;
    for(const auto &c:n.children)result+=count(c,kind);
    return result;
}
int main(int argc,char **argv){
#ifndef Q_OS_WIN
    qputenv("QT_QPA_PLATFORM","offscreen");
#endif
    QGuiApplication app(argc,argv);
    for(int i=1;i<=6;++i)CHECK(parse(QString(i,'#')+" heading")->children.at(0).number==i);
    auto tree=parse("> > ***nested***\n\n---\n\n1. one\n   - [x] ok\n   - [ ] todo\n\n~~old~~");
    CHECK(count(*tree,Kind::Quote)==2&&count(*tree,Kind::Rule)==1);
    CHECK(count(*tree,Kind::List)==2&&count(*tree,Kind::Task)==2);
    CHECK(count(*tree,Kind::Italic)==1&&count(*tree,Kind::Bold)==1&&count(*tree,Kind::Strike)==1);
    CHECK(parse("|L|C|R|\n|:-|:-:|-:|\n|x|y|z|")->children.at(0).meta=="lcr");
    CHECK(count(*parse("See [^a].\n\n[^a]: note"),Kind::Footnote)==1);
    CHECK(count(*parse("||**bold**|| ||again||"),Kind::Spoiler)==2);
    CHECK(count(*parse("==hi== H~2~O x^2^ ++u++"),Kind::Mark)==1);
    CHECK(count(*parse("**open * ||open"),Kind::Spoiler)==0);
    CHECK(count(*parse("\x60\x60\x60py\nprint(1)"),Kind::CodeBlock)==1);
    CHECK(count(*parse("https://example.org www.example.com"),Kind::Link)==2);
    for(auto s:{"javascript:alert(1)","data:text/html,test","file:///c:/a","http://trusted@evil.invalid","https://bad\\x","https://a/%0a","cmd:calc","//host","mailto:user@test.org"})CHECK(safeLink(s).isEmpty());
    CHECK(safeLink("https://example.org/test").startsWith("https:"));
    CHECK(parse("[x](javascript:alert)")->children.at(0).children.at(0).meta.isEmpty());
    CHECK(count(*parse("**broken"),Kind::Bold)==0);
    CHECK(count(*parse("~~done~~ H~2~O x^2^"),Kind::Sub)==1);
    CHECK(parse(QString(700,'>')+" hello")->kind==Kind::Literal);
    CHECK(parse(QString(6000,'x'))->text.size()==4000);
    QVariantMap users={{"alex",QVariantMap{{"id","u"},{"name","Alex"},{"color","#85bbde"}}}};
    CHECK(mentioned("hi **@alex**",users,"u"));
    CHECK(!mentioned("\x60@alex\x60 ||@alex|| a@alex",users,"u"));
    ChatView view;view.setWidth(580);view.setHeight(800);view.setMembers(users);
    view.setPalette({{"ink",QColor("#e5ebf5")},{"accent",QColor("#b29aff")},{"line",QColor("#535360")},
        {"positive",QColor("#65dcb0")},{"negative",QColor("#ff8e9d")},{"dim",QColor("#a4b4ce")}});
    auto layout=[&](QString src){view.setSource(src);view.updatePolish();};
    layout("![alt](https://bad.invalid/p) <script>alert(1)</script>");
    CHECK(!view.plain().contains("bad.invalid")&&view.plain().contains("<script>"));
    layout("[visible](https://example.org/a)");
    QString opened;
    QObject::connect(&view,&ChatView::openLink,[&](QString url){opened=url;});
    for(auto e:{QEvent::MouseButtonPress,QEvent::MouseButtonRelease}){
        QMouseEvent click(e,QPointF(8,8),QPointF(8,8),Qt::LeftButton,Qt::LeftButton,Qt::NoModifier);
        if(e==QEvent::MouseButtonPress)view.mousePressEvent(&click);else view.mouseReleaseEvent(&click);
    }
    CHECK(opened=="https://example.org/a");
    layout("||secret|| ||second||");
    CHECK(!view.plain().contains("secret"));
    for(auto e:{QEvent::MouseButtonPress,QEvent::MouseButtonRelease}){
        QMouseEvent click(e,QPointF(8,8),QPointF(8,8),Qt::LeftButton,Qt::LeftButton,Qt::NoModifier);
        if(e==QEvent::MouseButtonPress)view.mousePressEvent(&click);else view.mouseReleaseEvent(&click);
    }
    view.updatePolish();CHECK(view.plain().contains("secret")&&!view.plain().contains("second"));
    QString demo=QString::fromUtf8(R"md(# Remote :rocket:
### Разметка сообщений
**Жирный и *курсив***, ==маркер==, ++линия++, ~~старое~~, ||скрыто|| и @alex
> Цитата
> > Второй уровень

- [x] Проверить список
- [ ] Обсудить изменения
  - Вложенный пункт

| Проект | Версия | Задачи |
|:--|:--:|--:|
| Remote | 2.9.5 | 12 |
| Клиент | Qt | 3 |

Код §foo()§, H~2~O, x^2^, $E=mc^2$, $\frac{1}{2} \pi$ [^a]

§§§python
def welcome(name):
    # Проверка подсветки
    return "Hello, " + name
§§§

---

[^a]: Сноска.)md").replace("§",QString(1,QChar(96)));
    layout(demo);CHECK(view.plain().contains("🚀")&&view.plain().contains("π"));
    CHECK(!view.plain().contains('$')&&!view.plain().contains("mc^2"));
    CHECK(count(*parse("$E=mc^2$"),Kind::Math)==1);
    auto start=parseCount();view.setWidth(560);view.updatePolish();CHECK(start==parseCount());
    QImage img(580,800,QImage::Format_ARGB32_Premultiplied);
    img.fill(QColor("#181818"));QPainter painter(&img);painter.translate(10,8);
    view.paint(&painter);if(qEnvironmentVariableIsSet("MD_PREVIEW"))img.save(qgetenv("MD_PREVIEW"));
    int corpus=0;
    for(auto name:{"spec","extensions","regression"}){
        QFile f(QCoreApplication::applicationDirPath()+"/_deps/cmark-src/test/"+name+".txt");
        if(!f.open(QIODevice::ReadOnly))continue;
        bool inside=false;QString src;
        while(!f.atEnd()){
            auto line=QString::fromUtf8(f.readLine());
            if(line.startsWith(QString(32,QChar(96)))){inside=!inside;src.clear();continue;}
            if(!inside)continue;
            if(line.trimmed()=="."){layout(src);view.paint(&painter);++corpus;continue;}
            src+=line;
        }
    }
    QElapsedTimer clock;clock.start();
    for(int i=0;i<2000;i++){layout(demo+QString::number(i));view.paint(&painter);}
    auto ms=clock.elapsed();start=parseCount();clock.start();
    for(int i=0;i<2000;i++)parse(demo+QString::number(i));
    printf("corpus=%d, 2000 parse/layout/paint=%lld ms, cache=%lld ms, misses=%llu\n",corpus,ms,clock.elapsed(),parseCount()-start);
    CHECK(parseCount()==start);
    return 0;
}
