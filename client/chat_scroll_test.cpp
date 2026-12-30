#include "chatview.h"
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QTimer>
#include <QQuickWindow>
#include <QMouseEvent>
#include <QTemporaryDir>
#include <QImage>

int main(int argc,char **argv){
    QGuiApplication app(argc,argv);
    qmlRegisterType<Chat::ChatView>("Remote.Chat",1,0,"ChatMarkdown");
    QString sample=QString::fromUtf8(R"md(# Проверка :rocket: 👩🏽‍💻
## **Жирный** и *курсив*
### ***Вместе*** ~~удалено~~ ++текст++ ==цвет==
#### H~2~O и x^2^
##### $E=mc^2$ $\alpha + \pi$
###### [ссылка](https://example.org) @alex

---

> **Вложенная цитата**
> > _Ещё уровень_ ||скрытый **текст**||
> > - [x] готово
> > - [ ] осталось
> >   1. первый
> >   2. второй

| Слева | Центр | Справа |
|:---|:---:|---:|
| §inline§ | :heart: | **42** |
| ~тест~ | [текст](https://example.org) | _123_ |
| | 👨‍👩‍👧‍👦 | |

§§§cpp
int main() { return 42; } // комментарий
§§§

§§§python
def render(message):
    print("abcdefghijklmnopqrstuvwxyz0123456789abcdefghijklmnopqrstuvwxyz0123456789", message)
§§§

![описание](https://example.invalid/i.png) <b>текст</b> [^a]

العربية 中文 שלום 🇷🇺 🏳️‍🌈 е́ 😀  
перенос строки и \*экранирование\*

[^a]: Проверка сноски.

)md").replace("§",QChar(96));
    sample=(sample+sample+QString("**@alex** :rocket: ||скрыто|| §код§ $x^2$\n\n").replace("§",QChar(96)).repeated(50)).left(2000);
    QString history=QString::fromUtf8(R"md(# Заголовок H1
## Заголовок H2
### Заголовок H3
#### Заголовок H4
##### Заголовок H5
###### Заголовок H6
Альтернативный H1
===
Альтернативный H2
---

Обычный текст, **жирный**, __жирный__, *курсив*, _курсив_, ***жирный курсив***, ~~зачёркнутый~~, **жирный и _курсив_**, ==выделенный==, ||Спойлер||.

Первая строка\
Вторая строка с переносом.

Новый абзац. Emoji: 🚀 😎 🔥 :smile:

> Цитата первого уровня.
> **Форматирование внутри цитаты.**
> > Вложенная цитата.
> > > Третий уровень.

- Первый элемент
  - Вложенный элемент
    - Третий уровень
- Второй элемент
- Третий элемент

1. Первый пункт
2. Второй пункт
   1. Вложенный пункт
   2. Ещё один пункт
3. Третий пункт

- [x] Выполнено
- [ ] Не выполнено
- [X] Выполнено

|Название|Значение|Статус|
|:---|:---:|---:|
|CPU|42%|**OK**|
|RAM|2 ГБ|~~ERR~~|
|§Disk§|128 ГБ|OK|

Встроенный код: §Console.WriteLine()§.

§§§csharp
public record User(int Id, string Name);
// Комментарий
var user = new User(1, "Admin");
§§§

§§§json
{"name":"Remote","enabled":true}
§§§

§§§
Блок без указания языка
**Не жирный текст**
§§§

    Код через отступ

[Ссылка](https://example.com)
[Ссылка с подсказкой](https://example.com "Тест")
https://example.com
<https://example.com>
<test@example.com>
[Ссылочное определение][id]

[id]: https://example.com

![Изображение](https://example.invalid/a)
![Недоступное изображение](x)

Сноска[^1].
H~2~O, x^2^, $E=mc^2$
$$\frac{a}{b}=\sqrt{x}$$

Экранирование: \*текст\* \# \_ \§ \[ \]
Незакрытые: **жирный, *курсив, ~~текст.

<b>HTML</b> <u>Подчёркнутый</u>
<script>alert(1)</script>

<img src="x" onerror="alert(1)">
[Опасная ссылка](javascript:alert(1))

<!-- Скрытый комментарий -->

&amp; &lt; &gt; &copy;

[^1]: Текст сноски.)md").replace("§",QChar(96));
    qInfo()<<"Sample lengths"<<sample.size()<<history.size();
    QTemporaryDir images;
    QImage tile(640,360,QImage::Format_RGB32);
    for(int i=0;i<11;++i){
        tile.fill(QColor::fromHsv(i*30,190,170));
        if(!tile.save(images.filePath(QString::number(i)+".png")))return 5;
    }
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty("folder",QUrl::fromLocalFile(images.path()+"/").toString());
    engine.rootContext()->setContextProperty("historyText",history);
    engine.rootContext()->setContextProperty("sampleText",sample);
    engine.loadData(R"qml(
import QtQuick
import Remote.Chat 1.0
Window {
    id: win
    width: 560; height: 540; visible: true
    property int visits: 0
    property int tails: 0
    property int rounds: 0
    ListView {
        id: list
        anchors.fill: parent
        model: 19
        cacheBuffer: 540
        delegate: Item {
            id: row
            required property int index
            width: list.width
            height: Math.max(90,body.implicitHeight + 55) + preview.height
            Image {
                id: preview
                y: body.implicitHeight+8
                asynchronous: true
                cache: false
                width: 256
                height: row.index<11 ? 144 : 0
                source: row.index<11 ? folder+row.index+".png" : ""
            }
            ChatMarkdown {
                id: body
                width: row.width
                height: Math.min(800,implicitHeight)
                y: Math.min(implicitHeight-height,Math.max(0,Math.floor((list.contentY-row.y)/64)*64))
                offset: y
                onOffsetChanged: if(row.index===9 && offset>0 && offset+height>=implicitHeight) win.tails++
                members: ({alex:{id:"u",name:"Alex",color:"#85bbde"}})
                styleColors: ({ink:"white",dim:"gray",line:"gray",accent:"cyan",positive:"green",negative:"red"})
                source: row.index===9 ? historyText : row.index%7===2 ? sampleText : "Message "+row.index+"\n\n**sample**"
                Component.onCompleted: if(row.index===9) win.visits++
            }
        }
    }
    Item {
        property int direction: -1
        property int steps: 0
        objectName: "driver"
        function step() {
            if(steps%100===0) console.log(steps,list.contentY,list.contentHeight,list.originY)
            if(++steps===1){list.positionViewAtEnd();return}
            if(direction<0 && list.atYBeginning) direction=1
            else if(direction>0 && list.atYEnd){
                direction=-1
                win.rounds++
                console.log("round",win.rounds,"visits",win.visits,"tails",win.tails)
                if(win.rounds===12){Qt.exit(win.tails>=12 && win.visits>=12 ? 0 : 2);return}
                win.width=win.width===560 ? 340 : 560
            }
            list.contentY=Math.max(list.originY,Math.min(list.originY+list.contentHeight-list.height,list.contentY+direction*138))
        }
    }
}
)qml");
    if(engine.rootObjects().isEmpty())return 1;
    auto driver=engine.rootObjects().first()->findChild<QObject*>("driver");
    if(!driver)return 4;
    QTimer tick;
    auto window=qobject_cast<QQuickWindow*>(engine.rootObjects().first());
    QObject::connect(&tick,&QTimer::timeout,driver,[driver,window]{
        QMetaObject::invokeMethod(driver,"step");
        static int step=0;
        ++step;
        QPointF point(30+(step*17)%260,180+(step*37)%300);
        QMouseEvent move(QEvent::MouseMove,point,window->mapToGlobal(point),Qt::NoButton,Qt::NoButton,Qt::NoModifier);
        QCoreApplication::sendEvent(window,&move);
    });
    tick.start(12);
    QTimer::singleShot(80000,&app,[]{QCoreApplication::exit(3);});
    return app.exec();
}
