#pragma once
#include <QTextDocument>
#include <QTextBlock>
#include <QTextList>
#include <QTextFragment>

// Never pass the original markup or a resource URL to the QML renderer.
class RemoteMarkdown final : public QTextDocument {
    QVariant loadResource(int, const QUrl &) override {return {};}
public:
    static QString render(const QString &source) {
        RemoteMarkdown doc;
        doc.setMarkdown(source,MarkdownFeatures(MarkdownDialectGitHub)|MarkdownNoHTML);
        QString out;
        for(auto block=doc.begin();block.isValid();block=block.next()){
            if(!out.isEmpty())out+="<br>";
            const auto format=block.blockFormat();
            if(format.headingLevel())out+="<b>";
            if(format.intProperty(QTextFormat::BlockQuoteLevel)>0)out+="│ ";
            if(auto list=block.textList()){
                const auto mark=list->itemText(block);
                out+=mark.isEmpty()?"• ":mark.toHtmlEscaped()+" ";
            }
            for(auto it=block.begin();!it.atEnd();++it){
                const auto frag=it.fragment();
                if(!frag.isValid())continue;
                auto style=frag.charFormat();
                if(style.isImageFormat()){out+="[изображение]";continue;}
                auto text=frag.text().toHtmlEscaped().replace(QChar::LineSeparator,"<br>");
                if(style.fontFixedPitch()||format.hasProperty(QTextFormat::BlockCodeLanguage))text="<tt>"+text+"</tt>";
                if(style.fontWeight()>=QFont::Bold)text="<b>"+text+"</b>";
                if(style.fontItalic())text="<i>"+text+"</i>";
                if(style.fontStrikeOut())text="<s>"+text+"</s>";
                out+=text;
            }
            if(format.headingLevel())out+="</b>";
        }
        return out;
    }
};
