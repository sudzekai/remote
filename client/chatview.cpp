#include "chatview.h"
#include <QClipboard>
#include <QCursor>
#include <QGuiApplication>
#include <QPainter>
#include <QRegularExpression>
#include <QTextLayout>
#include <QTextCharFormat>
#include <cmath>

namespace Chat {
namespace {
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
QColor alpha(QColor c,qreal a){c.setAlphaF(a);return c;}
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
QString raw(const Node &n){
    QString out=n.kind==Kind::Break?" ":n.text;
    for(const auto &c:n.children)out+=raw(c);
    return out;
}
// Mathematical notation without executing TeX commands.
void math(Rich &r,QString t,QTextCharFormat f){
    f.setFontFamilies({"Cambria Math","Segoe UI"});
    static const QHash<QString,QString> names={
        {"alpha","α"},{"beta","β"},{"gamma","γ"},{"delta","δ"},{"epsilon","ε"},{"theta","θ"},{"mu","μ"},
        {"rho","ρ"},{"sigma","σ"},{"omega","ω"},{"lambda","λ"},{"pi","π"},{"phi","φ"},{"tau","τ"},
        {"Delta","Δ"},{"Omega","Ω"},{"Sigma","Σ"},{"sum","∑"},{"prod","∏"},{"int","∫"},{"infty","∞"},
        {"times","×"},{"cdot","·"},{"pm","±"},{"le","≤"},{"ge","≥"},{"leq","≤"},{"geq","≥"},{"neq","≠"},
        {"approx","≈"},{"to","→"},{"rightarrow","→"},{"partial","∂"},{"in","∈"},{"forall","∀"},{"sqrt","√"},
        {"div","÷"},{"sin","sin"},{"cos","cos"},{"log","log"},{"lim","lim"},{"tan","tan"},{"ln","ln"}};
    static const QRegularExpression cmd(R"(\\([A-Za-z]+))"),frac(R"(\\frac\{([^{}]{1,96})\}\{([^{}]{1,96})\})"),
        index(R"(([\^_])(?:\{([^{}]{1,120})\}|([^\s{}])))");
    QString out;int prev=0;auto it=cmd.globalMatch(t);
    while(it.hasNext()){
        auto m=it.next();out+=t.mid(prev,m.capturedStart()-prev)+names.value(m.captured(1),m.captured());
        prev=m.capturedEnd();
    }
    t=out+t.mid(prev);t.replace(frac,"^{\\1}⁄_{\\2}");
    it=index.globalMatch(t);prev=0;
    while(it.hasNext()){
        auto m=it.next();r.add(t.mid(prev,m.capturedStart()-prev),f);
        auto part=f;part.setVerticalAlignment(m.captured(1)=="^"?QTextCharFormat::AlignSuperScript:QTextCharFormat::AlignSubScript);
        r.add(m.captured(2)+m.captured(3),part);prev=m.capturedEnd();
    }
    r.add(t.mid(prev),f);
}
Rich highlight(const Node &n,const Ink &ink){
    Rich r;r.text=n.text;
    if(r.text.endsWith('\n'))r.text.chop(1);
    auto lang=n.meta.toLower();
    if(lang.isEmpty()||lang=="text"||lang=="plain"||lang=="txt")return r;
    static const QRegularExpression cTokens(R"rx(//[^\n]*|/\*[\s\S]*?\*/|"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|\x60[^\x60]*\x60|\b(?:0x[\da-fA-F]+|\d+(?:\.\d+)?)\b|[A-Za-z_]\w*)rx");
    static const QRegularExpression hashTokens(R"rx(#[^\n]*|"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|\b\d+(?:\.\d+)?\b|[A-Za-z_]\w*)rx");
    static const QRegularExpression sqlTokens(R"rx(--[^\n]*|'[^']*'|"[^"]*"|\b\d+(?:\.\d+)?\b|[A-Za-z_]\w*)rx");
    static const QSet<QString> words=[]{
        auto w=QString("if else elif then end for while in of do switch match case break continue return throw try except catch finally const let var function func fn def async await yield void int string bool float double auto new this self class public private static using namespace struct type enum package from import export include true false null nil none not and or is as with pass go defer range interface extends implements default select where join inner left right order group by insert into values update set delete create table limit distinct on use mut pub impl mod use echo fi done local").split(' ');
        return QSet<QString>(w.begin(),w.end());
    }();
    static const QSet<QString> hashLang={"py","python","rb","ruby","bash","sh","shell","yaml","yml","toml","powershell","ps1"};
    auto it=(hashLang.contains(lang)?hashTokens:lang=="sql"?sqlTokens:cTokens).globalMatch(r.text);
    while(it.hasNext()){
        auto m=it.next();auto s=m.captured();QTextCharFormat f;
        if(s.startsWith('/')||s.startsWith('#')||s.startsWith("--"))f.setForeground(ink.dim);
        else if(s.front().isDigit())f.setForeground(ink.negative);
        else if(!s.front().isLetterOrNumber()&&s.front()!='_')f.setForeground(ink.positive);
        else if(words.contains(s.toLower())){f.setForeground(ink.accent);f.setFontWeight(QFont::Bold);}
        else continue;
        r.spans.append({int(m.capturedStart()),int(m.capturedLength()),f});
    }
    return r;
}
struct Run {QPointF pos;std::unique_ptr<QTextLayout> layout;int start,area;};
struct Decoration { QRectF box; QColor color; qreal radius; int area; };
struct Region {
    QRectF clip,copy;
    QString payload;
    qreal shift=0,limit=0;
    QString language;
    QRectF bar()const{return {clip.left(),clip.bottom()+3,clip.width(),10};}
    QRectF thumb()const{
        auto b=bar();qreal w=qMax(24.,b.width()*b.width()/(b.width()+limit));
        return {b.x()+shift/limit*(b.width()-w),b.y()+2,w,5};
    }
};
}
struct ChatView::Page {
    const ChatView &view;
    Ink ink;
    qreal width,y=0;
    QString plain;
    std::vector<Run> runs;
    std::vector<Decoration> decorations;
    std::vector<Region> regions;
    Page(const ChatView &v):view(v),ink(v.colors),width(v.width()){}
    void box(QRectF rect,QColor c,qreal r=0,int area=-1){
        decorations.push_back({rect,c,r,area});
    }
    void spans(const Node &n,Rich &r,QTextCharFormat f={}){
        switch(n.kind){
        case Kind::Bold:f.setFontWeight(QFont::Bold);break;
        case Kind::Italic:f.setFontItalic(true);break;
        case Kind::Underline:f.setFontUnderline(true);break;
        case Kind::Strike:f.setFontStrikeOut(true);break;
        case Kind::Super:f.setVerticalAlignment(QTextCharFormat::AlignSuperScript);break;
        case Kind::Sub:f.setVerticalAlignment(QTextCharFormat::AlignSubScript);break;
        case Kind::Mark:f.setBackground(alpha(ink.accent,.3));break;
        case Kind::Break:r.add("\n",f);return;
        case Kind::Literal:r.add(n.text,f);return;
        case Kind::Code:
            f.setFontFamilies({ink.mono.family()});f.setForeground(ink.positive);
            f.setProperty(Badge,alpha(ink.dim,.16));r.add(" "+n.text+" ",f);return;
        case Kind::Spoiler:
            if(!view.revealed.contains(n.number)){
                f.setProperty(Spoil,n.number);f.setProperty(Badge,alpha(ink.accent,.2));
                f.setForeground(ink.accent);r.add(" Спойлер ",f);return;
            }
            break;
        case Kind::Math:math(r,raw(n),f);return;
        case Kind::Reference:
            f.setVerticalAlignment(QTextCharFormat::AlignSuperScript);f.setForeground(ink.accent);
            r.add("["+n.text+"]",f);return;
        case Kind::Image:r.add("["+ (raw(n).isEmpty()?QString("Изображение"):raw(n))+"]",f);return;
        case Kind::Link:
            if(!n.meta.isEmpty()){f.setAnchorHref(n.meta);f.setForeground(ink.accent);f.setFontUnderline(true);}
            break;
        case Kind::Text:{
            int start=0;
            for(int i=0;(i=n.text.indexOf('@',i))>=0;i++){
                auto m=lookup(n.text,i,view.users);if(!m.length)continue;
                r.add(n.text.mid(start,i-start),f);
                auto tag=f;QColor c(m.color);tag.setForeground(c);tag.setProperty(Badge,alpha(c,.19));
                tag.setFontWeight(QFont::DemiBold);r.add("@"+m.name,tag);
                start=i+m.length;i=start-1;
            }
            r.add(n.text.mid(start),f);return;
        }
        default:break;
        }
        for(const auto &child:n.children)spans(child,r,f);
    }
    qreal place(Rich r,qreal x,qreal at,qreal w,QFont font,int area=-1,Qt::Alignment alignment=Qt::AlignLeft,bool wrap=true){
        auto layout=std::make_unique<QTextLayout>(QString(r.text).replace('\n',QChar::LineSeparator),font);
        layout->setCacheEnabled(true);layout->setFormats(r.spans);
        QTextOption opt;opt.setAlignment(alignment);opt.setWrapMode(wrap?QTextOption::WrapAtWordBoundaryOrAnywhere:QTextOption::NoWrap);
        opt.setTabStopDistance(4*QFontMetricsF(font).horizontalAdvance(' '));layout->setTextOption(opt);
        qreal h=0;layout->beginLayout();
        while(true){
            auto line=layout->createLine();if(!line.isValid())break;
            line.setLineWidth(qMax(1.,w));line.setPosition({0,h});h+=std::ceil(line.height())+2;
        }
        layout->endLayout();
        for(const auto &range:r.spans){
            if(!range.format.hasProperty(Badge))continue;
            for(int i=layout->lineForTextPosition(range.start).lineNumber();i>=0&&i<layout->lineCount();i++){
                auto line=layout->lineAt(i);int start=line.textStart(),end=start+line.textLength();
                if(start>=range.start+range.length)break;
                auto l=line.cursorToX(qMax(start,range.start)),right=line.cursorToX(qMin(end,range.start+range.length));
                box({x+qMin(l,right)-1,at+line.y(),qAbs(right-l)+2,line.height()},range.format.property(Badge).value<QColor>(),5,area);
            }
        }
        if(!plain.isEmpty())plain+='\n';
        runs.push_back({{x,at},std::move(layout),int(plain.size()),area});
        plain+=r.text;
        return h;
    }
    void code(const Node &n,qreal x){
        int id=regions.size();auto w=width-x;
        qreal start=y;y+=36;
        auto h=place(highlight(n,ink),x+11,y,w-22,ink.mono,id,Qt::AlignLeft,false);
        auto overflow=qMax(0.,runs.back().layout->maximumWidth()-w+22);
        regions.push_back({{x,y,w,h},{qMax(x,x+w-105),start,qMin(105.,w),32},n.text,0,overflow,n.meta.isEmpty()?QString("Текст"):n.meta});
        y+=h+(overflow>0?19:10);
        box({x,start,w,y-start},alpha(ink.dim,.095),10);
        box({x,start+31,w,1},ink.line);
        y+=7;
    }
    void table(const Node &n,qreal x){
        const int cols=n.meta.size();if(!cols)return;
        int id=regions.size();qreal start=y;
        QVector<qreal> widths(cols,32);std::vector<Rich> cells;
        QFont header=ink.base;header.setBold(true);
        for(auto &row:n.children){
            int i=0;
            for(auto &cell:row.children){
                if(i==cols)break;
                Rich r;spans(cell,r);
                QTextLayout probe(r.text,row.kind==Kind::Header?header:ink.base);probe.setFormats(r.spans);
                probe.beginLayout();auto line=probe.createLine();if(line.isValid())line.setLineWidth(100000);probe.endLayout();
                widths[i]=qMax(widths[i],qMin(340.,std::ceil(probe.maximumWidth())+22));++i;
                cells.push_back(std::move(r));
            }
            while(i++<cols)cells.emplace_back();
        }
        qreal total=0;for(auto val:widths)total+=val;
        int at=0;
        for(auto &row:n.children){
            qreal left=x,h=20;
            for(int i=0;i<cols;i++){
                auto align=n.meta[i]=='c'?Qt::AlignHCenter:n.meta[i]=='r'?Qt::AlignRight:Qt::AlignLeft;
                h=qMax(h,place(std::move(cells[at++]),left+10,y+5,widths[i]-20,row.kind==Kind::Header?header:ink.base,id,align));
                left+=widths[i];
            }
            if(row.kind==Kind::Header)box({x,y,total,h+10},alpha(ink.accent,.12),0,id);
            box({x,y,total,1},ink.line,0,id);y+=h+10;
        }
        qreal left=x;
        for(auto w:widths){box({left,start,1,y-start},ink.line,0,id);left+=w;}
        box({left-1,start,1,y-start},ink.line,0,id);box({x,y-1,total,1},ink.line,0,id);
        regions.push_back({{x,start,qMin(total,width-x),y-start},{},{},0,qMax(0.,total-width+x)});
        y+=total>width-x?20:7;
    }
    void block(const Node &n,qreal indent=1,bool compact=false){
        qreal x=qMin(indent,qMax(1.,width-115)),start=y;
        switch(n.kind){
        case Kind::Document:for(auto &child:n.children)block(child,x);break;
        case Kind::Rule:box({x,y+5,width-x,2},ink.line);y+=16;break;
        case Kind::Quote:
            for(auto &child:n.children)block(child,x+15,compact);
            box({x,start,3,qMax(8.,y-start-4)},alpha(ink.accent,.75),1.5);break;
        case Kind::List:{
            auto index=n.number;
            for(auto &child:n.children){
                auto before=y;
                bool task=child.kind==Kind::Task;
                auto label=task?(child.number?"☑":"☐"):n.meta.isEmpty()?QString("•"):QString::number(index++)+n.meta;
                auto w=qMax(20.,QFontMetricsF(ink.base).horizontalAdvance(label)+6);
                Rich r;QTextCharFormat f;f.setForeground(task&&child.number?ink.positive:ink.dim);r.add(label,f);
                place(std::move(r),x,y,w,ink.base);
                for(auto &part:child.children)block(part,x+w,true);
                y=qMax(before+21,y);
            }
            if(!compact)y+=4;break;
        }
        case Kind::Footnote:{
            Rich r;r.text="["+QString::number(n.number)+"]";
            place(std::move(r),x,y,38,ink.base);
            for(auto &child:n.children)block(child,x+39,true);
            break;
        }
        case Kind::CodeBlock:code(n,x);break;
        case Kind::Table:table(n,x);break;
        default:{
            QFont font=ink.base;
            if(n.kind==Kind::Heading){
                static constexpr int sizes[]={14,28,24,21,19,17,15};
                font.setPixelSize(sizes[qBound(1,n.number,6)]);font.setBold(true);
                if(y>0)y+=3;
            }
            Rich r;spans(n,r);
            y+=place(std::move(r),x,y,width-x-2,font)+(compact?1:6);
        }
        }
    }
    void apply(QPainter *p,int area)const{
        if(area<0)return;
        auto &a=regions[area];p->setClipRect(a.clip,Qt::IntersectClip);p->translate(-a.shift,0);
    }
    struct Hit {int pos=-1,spoiler=0,copy=-1,bar=-1;QString url;};
    Hit hit(QPointF pt)const{
        Hit h;
        for(int i=0;i<int(regions.size());++i){
            auto &a=regions[i];if(a.copy.contains(pt)){h.copy=i;return h;}
            if(a.limit>0&&a.bar().contains(pt)){h.bar=i;return h;}
        }
        qreal nearest=1e12;
        for(auto &r:runs){
            QPointF local=pt-r.pos;
            if(r.area>=0)local.rx()+=regions[r.area].shift;
            auto &l=*r.layout;
            if(!l.lineCount())continue;
            auto bounds=l.boundingRect();
            auto d=qMax(0.,qMax(bounds.top()-local.y(),local.y()-bounds.bottom()))*10000+
                qMax(0.,qMax(bounds.left()-local.x(),local.x()-bounds.right()));
            if(d>=nearest)continue;
            nearest=d;
            auto line=l.lineAt(0);
            for(int i=1;i<l.lineCount()&&l.lineAt(i).y()<=local.y();++i)line=l.lineAt(i);
            h.pos=r.start+line.xToCursor(local.x());
            if(!line.naturalTextRect().contains(local))continue;
            int index=line.xToCursor(local.x(),QTextLine::CursorOnCharacter);
            for(auto &f:l.formats())if(index>=f.start&&index<f.start+f.length){
                h.url=f.format.anchorHref();h.spoiler=f.format.intProperty(Spoil);break;
            }
            break;
        }
        return h;
    }
};

ChatView::ChatView(QQuickItem *parent):QQuickPaintedItem(parent){
    setAcceptedMouseButtons(Qt::LeftButton);setKeepMouseGrab(true);
    setAcceptHoverEvents(true);setCursor(Qt::IBeamCursor);
}
ChatView::~ChatView()=default;
void ChatView::invalidate(){
    if(pending)return;
    pending=true;
    // Keep virtualized list geometry current even before the next scene-graph
    // frame, including a minimized window. Coalesce bindings in the same turn.
    QMetaObject::invokeMethod(this,[this]{if(pending)updatePolish();},Qt::QueuedConnection);
}
void ChatView::setSource(const QString &v){
    if(text==v)return;
    text=v;tree=v.isEmpty()?nullptr:parse(v);revealed.clear();anchor=cursor=drag=-1;
    invalidate();emit changed();
}
void ChatView::setPalette(const QVariantMap &v){if(colors!=v){colors=v;invalidate();emit paletteChanged();}}
void ChatView::setMembers(const QVariantMap &v){if(users!=v){users=v;if(text.contains('@'))invalidate();emit membersChanged();}}
void ChatView::setOffset(qreal v){if(top!=v){top=v;update();emit offsetChanged();}}
void ChatView::geometryChange(const QRectF &r,const QRectF &old){
    QQuickPaintedItem::geometryChange(r,old);if(old.width()!=r.width())invalidate();
}
void ChatView::updatePolish(){
    pending=false;drag=-1;
    page=std::make_unique<Page>(*this);
    if(tree&&width()>0)page->block(*tree);
    setImplicitHeight(qMax(0.,page->y-4));
    update();emit layoutChanged();
}
QString ChatView::plain()const{return page?page->plain:QString();}
void ChatView::paint(QPainter *p){
    if(!page)return;
    p->save();p->translate(0,-top);p->setRenderHint(QPainter::Antialiasing);
    auto &ink=page->ink;
    p->setPen(Qt::NoPen);
    for(auto &d:page->decorations){
        if(d.box.bottom()<top||d.box.top()>top+height())continue;
        p->save();page->apply(p,d.area);p->setBrush(d.color);p->drawRoundedRect(d.box,d.radius,d.radius);p->restore();
    }
    for(auto &a:page->regions){
        if(!a.copy.isEmpty()){
            p->setFont(ink.base);p->setPen(ink.dim);
            auto label=QRectF(a.clip.x()+10,a.copy.y(),qMax(0.,a.copy.x()-a.clip.x()-14),32);
            p->drawText(label,Qt::AlignVCenter|Qt::AlignLeft,QFontMetrics(ink.base).elidedText(a.language,Qt::ElideRight,int(label.width())));
            p->setPen(ink.accent);p->drawText(a.copy,Qt::AlignCenter,"Копировать");
        }
        if(a.limit>0){
            p->setPen(Qt::NoPen);p->setBrush(ink.line);p->drawRoundedRect(a.bar().adjusted(0,2,0,-3),2,2);
            p->setBrush(ink.dim);p->drawRoundedRect(a.thumb(),2,2);
        }
    }
    p->setPen(ink.text);
    for(auto &r:page->runs){
        if(r.pos.y()>top+height()||r.pos.y()+r.layout->boundingRect().height()<top)continue;
        p->save();page->apply(p,r.area);
        QList<QTextLayout::FormatRange> sel;
        if(cursor!=anchor&&anchor>=0&&cursor>=0){
            int start=qMax(0,qMin(cursor,anchor)-r.start);
            int end=qMin(int(r.layout->text().size()),qMax(cursor,anchor)-r.start);
            if(end>start){QTextCharFormat f;f.setBackground(alpha(ink.accent,.5));sel.append({start,end-start,f});}
        }
        r.layout->draw(p,r.pos,sel,QRectF(0,top,1000000,height()));p->restore();
    }
    p->restore();
}
void ChatView::mousePressEvent(QMouseEvent *e){
    if(!page)return;
    forceActiveFocus(Qt::MouseFocusReason);pressed=e->position()+QPointF(0,top);
    auto h=page->hit(pressed);drag=h.bar;
    if(drag>=0){
        auto &a=page->regions[drag];dragX=a.shift;
        if(!a.thumb().contains(pressed)){
            auto w=a.thumb().width();
            dragX=a.shift=qBound(0.,(pressed.x()-a.clip.x()-w/2)*a.limit/qMax(1.,a.clip.width()-w),a.limit);
        }
    }
    anchor=cursor=h.pos;update();
}
void ChatView::mouseMoveEvent(QMouseEvent *e){
    if(!page)return;
    auto pt=e->position()+QPointF(0,top);
    if(drag>=0){
        auto &a=page->regions[drag];
        a.shift=qBound(0.,dragX+(pt.x()-pressed.x())*a.limit/qMax(1.,a.bar().width()-a.thumb().width()),a.limit);
    }else if(anchor>=0)cursor=page->hit(pt).pos;
    update();
}
void ChatView::mouseReleaseEvent(QMouseEvent *e){
    if(!page)return;
    auto pt=e->position()+QPointF(0,top);drag=-1;
    if((pt-pressed).manhattanLength()>4||anchor!=cursor)return;
    auto h=page->hit(pt);
    if(h.copy>=0){QGuiApplication::clipboard()->setText(page->regions[h.copy].payload);emit copied();}
    else if(h.spoiler){revealed.insert(h.spoiler);invalidate();}
    else if(!h.url.isEmpty())emit openLink(h.url);
}
void ChatView::mouseDoubleClickEvent(QMouseEvent *e){
    if(!page)return;
    cursor=anchor=page->hit(e->position()+QPointF(0,top)).pos;
    if(anchor<0)return;
    while(anchor>0&&!page->plain[anchor-1].isSpace())--anchor;
    while(cursor<page->plain.size()&&!page->plain[cursor].isSpace())++cursor;
    update();
}
void ChatView::hoverMoveEvent(QHoverEvent *e){
    if(!page)return;
    auto h=page->hit(e->position()+QPointF(0,top));
    setCursor(h.bar>=0?Qt::SizeHorCursor:h.copy>=0||!h.url.isEmpty()||h.spoiler?Qt::PointingHandCursor:Qt::IBeamCursor);
    if(hovered!=h.url){hovered=h.url;emit hoverChanged();}
}
void ChatView::hoverLeaveEvent(QHoverEvent *){hovered.clear();emit hoverChanged();}
void ChatView::keyPressEvent(QKeyEvent *e){
    if(!page)return;
    if(e->matches(QKeySequence::SelectAll)){anchor=0;cursor=page->plain.size();update();}
    else if(e->matches(QKeySequence::Copy)&&anchor>=0&&cursor>=0&&anchor!=cursor)
        QGuiApplication::clipboard()->setText(page->plain.mid(qMin(anchor,cursor),qAbs(anchor-cursor)));
    else e->ignore();
}
void ChatView::wheelEvent(QWheelEvent *e){
    e->ignore();
    if(!page)return;
    auto delta=e->pixelDelta().isNull()?e->angleDelta():e->pixelDelta();
    int dx=delta.x()?delta.x():e->modifiers().testFlag(Qt::ShiftModifier)?delta.y():0;
    for(auto &a:page->regions)if(dx&&a.limit>0&&a.clip.contains(e->position()+QPointF(0,top))){
        a.shift=qBound(0.,a.shift-dx,a.limit);update();e->accept();return;
    }
}
}
