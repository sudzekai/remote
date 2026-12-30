#include "format.h"
#include <QRegularExpression>

namespace Chat::Format {
QColor alpha(QColor c,qreal a){c.setAlphaF(a);return c;}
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
}
