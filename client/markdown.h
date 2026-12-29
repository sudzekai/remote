#pragma once
#include <QTextDocument>
#include <QTextBlock>
#include <QTextTable>
#include <QTextCursor>
#include <QTextList>
#include <QTextFragment>
#include <QRegularExpression>
#include <QUrl>
#include <QColor>

// Rebuild a small subset of rich text. Never load resources from messages.
class RemoteMarkdown final : public QTextDocument {
    QVariant loadResource(int, const QUrl &) override {return {};}
    static QString anchor(const QString &href,const QString &label){
        auto url=webLink(href);
        return url.isEmpty()?label:"<a href=\""+url.toHtmlEscaped()+"\">"+label+"</a>";
    }
    static QString inlineText(const QString &text,const QVariantMap &members,const QString &self,bool *mentioned){
        static const QRegularExpression token(R"rx((?<![\p{L}\p{N}_])(?:(?:https?://|www\.)[^\s<>"']+|@(?=[\p{L}\p{N}_])))rx",QRegularExpression::CaseInsensitiveOption);
        QString html;
        int pos=0;
        auto matches=token.globalMatch(text);
        while(matches.hasNext()){
            auto m=matches.next();
            if(m.capturedStart()<pos)continue;
            html+=text.mid(pos,m.capturedStart()-pos).toHtmlEscaped();
            pos=m.capturedEnd();
            QString word=m.captured();
            if(word!="@"){
                while(!word.isEmpty()&&QString(".,!?:;)]}»").contains(word.back())){
                    if(word.back()==')'&&word.count('(')>=word.count(')'))break;
                    word.chop(1);--pos;
                }
                html+=anchor(word.startsWith("www.",Qt::CaseInsensitive)?"https://"+word:word,word.toHtmlEscaped());
                continue;
            }
            QVariantMap person;
            for(int n=int(qMin<qsizetype>(64,text.size()-pos));n>0;--n){
                if(pos+n<text.size()){
                    QChar c=text[pos+n];
                    if(c.isLetterOrNumber()||c=='_'||c=='-'||(c=='.'&&pos+n+1<text.size()&&text[pos+n+1].isLetterOrNumber()))continue;
                }
                auto it=members.constFind(text.mid(pos,n).toLower());
                if(it==members.end())continue;
                person=it.value().toMap();pos+=n;break;
            }
            if(person.isEmpty()){html+="@";continue;}
            if(mentioned&&!self.isEmpty()&&person["id"].toString()==self)*mentioned=true;
            const auto color=QColor(person["color"].toString()).name();
            html+="<span style=\"color:"+color+";font-weight:600\">@"+person["name"].toString().toHtmlEscaped()+"</span>";
        }
        return html+text.mid(pos).toHtmlEscaped();
    }
public:
    static QString webLink(const QString &value){
        QUrl url(value,QUrl::StrictMode);
        if(!url.isValid()||url.host().isEmpty()||!url.userInfo().isEmpty()||
           (url.scheme()!="https"&&url.scheme()!="http"))return {};
        return url.toString(QUrl::FullyEncoded);
    }
    static QString render(QString source,const QVariantMap &members={},const QString &self={},bool *mentioned=nullptr,bool reveal=false) {
        RemoteMarkdown doc;
        static const QRegularExpression extras(R"rx(\x60{3}[\s\S]*?\x60{3}|\x60[^\x60]*\x60|(?<!\w)__(.+?)__(?!\w)|\|\|(.+?)\|\||\+\+(.+?)\+\+)rx");
        QString normalized;
        int last=0;
        auto tokens=extras.globalMatch(source);
        while(tokens.hasNext()){
            auto m=tokens.next();
            normalized+=source.mid(last,m.capturedStart()-last);
            if(m.hasCaptured(1))normalized+="*"+m.captured(1)+"*";
            else if(m.hasCaptured(2))normalized+=reveal?m.captured(2):QString(QChar(0xe001));
            else if(m.hasCaptured(3))normalized+=QChar(0xe002)+m.captured(3)+QChar(0xe003);
            else normalized+=m.captured();
            last=m.capturedEnd();
        }
        normalized+=source.mid(last);
        QStringList lines=normalized.split('\n');
        bool fenced=false;
        for(int i=0;i<lines.size();++i){
            if(lines[i].trimmed().startsWith("```")){fenced=!fenced;continue;}
            if(fenced)continue;
            if(lines[i].startsWith(". "))lines[i][0]='-';
            if(i+1<lines.size()&&!lines[i].isEmpty())lines[i]+="  ";
        }
        doc.setMarkdown(lines.join('\n'),MarkdownFeatures(MarkdownDialectGitHub)|MarkdownNoHTML);
        QString out;
        bool underline=false;
        QTextTable *table=nullptr;
        static constexpr int sizes[]={14,28,24,21,19,17,15};
        for(auto block=doc.begin();block.isValid();block=block.next()){
            const auto format=block.blockFormat();
            auto current=QTextCursor(block).currentTable();
            if(current!=table){
                if(table)out+="</table>";
                table=current;
                if(table)out+="<table width='100%' border='1' bordercolor='#858591' cellspacing='0' cellpadding='6'>";
            }
            if(table){
                const auto cell=table->cellAt(block.position());
                if(cell.column()==0)out+="<tr>";
                const auto align=format.alignment();
                const QString side=align.testFlag(Qt::AlignRight)?"right":align.testFlag(Qt::AlignHCenter)?"center":"left";
                out+="<td align='"+side+"'>";
            }else{
                if(block.length()==1)continue;
                if(!out.isEmpty()&&!out.endsWith("</table>"))out+="<br>";
            }
            const int heading=qBound(0,format.headingLevel(),6);
            if(heading)out+="<span style='font-size:"+QString::number(sizes[heading])+"px;font-weight:700'>";
            if(format.intProperty(QTextFormat::BlockQuoteLevel)>0)out+="│ ";
            if(auto list=block.textList()){
                const auto style=list->format().style();
                const int depth=qBound(0,list->format().indent()-1,8);
                out+=QString("&nbsp;&nbsp;&nbsp;").repeated(depth);
                const bool bullet=style==QTextListFormat::ListDisc||style==QTextListFormat::ListCircle||style==QTextListFormat::ListSquare;
                out+=(bullet?QStringList{"•","◦","▪"}[depth%3]:list->itemText(block).toHtmlEscaped())+"&nbsp;&nbsp;";
            }
            for(auto it=block.begin();!it.atEnd();++it){
                const auto frag=it.fragment();
                if(!frag.isValid())continue;
                auto style=frag.charFormat();
                if(style.isImageFormat()){out+="[изображение]";continue;}
                bool code=style.fontFixedPitch()||format.hasProperty(QTextFormat::BlockCodeLanguage);
                auto raw=frag.text();
                QString text;
                if(code)text="<tt>"+raw.toHtmlEscaped().replace(" ","&nbsp;")+"</tt>";
                else if(style.isAnchor())text=anchor(style.anchorHref(),raw.toHtmlEscaped());
                else {
                    int start=0;
                    for(int i=0;i<=raw.size();++i){
                        if(i<raw.size()&&(raw[i].unicode()<0xe001||raw[i].unicode()>0xe003))continue;
                        auto part=inlineText(raw.mid(start,i-start),members,self,mentioned);
                        text+=underline?"<u>"+part+"</u>":part;
                        if(i==raw.size())break;
                        if(raw[i].unicode()==0xe001)text+="<a href=\"spoiler:show\">▧ Спойлер</a>";
                        else underline=raw[i].unicode()==0xe002;
                        start=i+1;
                    }
                }
                text.replace(QChar::LineSeparator,"<br>");
                if(style.fontWeight()>=QFont::Bold)text="<b>"+text+"</b>";
                if(style.fontItalic())text="<i>"+text+"</i>";
                if(style.fontStrikeOut())text="<s>"+text+"</s>";
                out+=text;
            }
            if(heading)out+="</span>";
            if(table){
                out+="</td>";
                if(table->cellAt(block.position()).column()==table->columns()-1)out+="</tr>";
            }
        }
        if(table)out+="</table>";
        return out;
    }
};
