#include "markdown.h"
#include <QCache>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QUrl>
#include <cmark-gfm.h>
#include <cmark-gfm-extension_api.h>
#include <cmark-gfm-core-extensions.h>

namespace Chat {
QString safeLink(const QString &target){
    static const QRegularExpression forbidden(R"([\p{Cc}\p{Cf}\s\\]|%(?:0[0-9a-f]|1[0-9a-f]|7f|5c))",QRegularExpression::CaseInsensitiveOption);
    if(target.size()>2048 || forbidden.match(target).hasMatch())return {};
    QUrl url(target,QUrl::StrictMode);
    if(!url.isValid()||url.host().isEmpty()||url.authority().contains('@')||
       (url.scheme()!="https"&&url.scheme()!="http"))return {};
    return url.toString(QUrl::FullyEncoded);
}

Mention lookup(const QString &text,int at,const QVariantMap &members){
    if(members.isEmpty()||(at>0&&(text[at-1].isLetterOrNumber()||text[at-1]=='_')))return {};
    for(int n=int(std::min<qsizetype>(64,text.size()-at-1));n>0;--n){
        int end=at+1+n;
        if(end<text.size()){
            auto c=text[end];
            if(c.isLetterOrNumber()||c=='_'||c=='-'||(c=='.'&&end+1<text.size()&&text[end+1].isLetterOrNumber()))continue;
        }
        auto it=members.constFind(text.mid(at+1,n).toLower());
        if(it==members.cend())continue;
        const auto m=it.value().toMap();
        return {n+1,m.value("id").toString(),m.value("name").toString(),m.value("color").toString()};
    }
    return {};
}
static bool containsMention(const Node &node,const QVariantMap &members,const QString &self){
    if(node.kind==Kind::Image||node.kind==Kind::Spoiler)return false;
    if(node.kind==Kind::Text){
        for(int i=0;(i=node.text.indexOf('@',i))>=0;i++)
            if(lookup(node.text,i,members).id==self)return true;
    }
    for(const auto &child:node.children)if(containsMention(child,members,self))return true;
    return false;
}
bool mentioned(const QString &source,const QVariantMap &members,const QString &self){
    return !self.isEmpty()&&source.contains('@')&&containsMention(*parse(source),members,self);
}

static const QJsonObject &emoji(){
    static const auto data=[]{
        QFile f(":/emoji.json");if(!f.open(QIODevice::ReadOnly))return QJsonObject();
        return QJsonDocument::fromJson(f.readAll()).object();
    }();
    return data;
}

// Pair delimiters only in sibling text nodes. Code, destinations and raw
// literals are opaque. An unmatched delimiter survives as ordinary text.
static void extras(Node &parent,int &serial){
    static const QRegularExpression tokens(R"rx((\$\$?)(?!\s)([^$\n]{1,1600}?)(?<!\s)\1|\|\||==|\+\+|\$\$?|\^|~|:[\w+-]{1,48}:)rx");
    std::vector<Node> parts;
    struct Open {QString token;size_t pos;Kind kind;};
    std::vector<Open> stack;
    for(auto &child:parent.children){
        if(child.kind!=Kind::Text){parts.push_back(std::move(child));continue;}
        const QString &t=child.text;
        auto it=tokens.globalMatch(t);
        int start=0;
        while(it.hasNext()){
            auto m=it.next();auto token=m.captured();
            int a=m.capturedStart(),b=m.capturedEnd();
            if(m.hasCaptured(2)){
                if(a>start)parts.push_back({Kind::Text,t.mid(start,a-start)});
                parts.push_back({Kind::Math,m.captured(2),m.captured(1)});start=b;continue;
            }
            if(token.startsWith(':')){
                auto glyph=emoji().value(token.mid(1,token.size()-2)).toString();
                if(glyph.isEmpty())continue;
                if(a>start)parts.push_back({Kind::Text,t.mid(start,a-start)});
                parts.push_back({Kind::Text,glyph});start=b;continue;
            }
            if(a>start)parts.push_back({Kind::Text,t.mid(start,a-start)});
            start=b;
            if(!stack.empty()&&stack.back().token==token&&parts.size()>stack.back().pos+1&&
               !(a>0&&t[a-1].isSpace())){
                auto open=stack.back();stack.pop_back();
                Node n{open.kind};
                if(n.kind==Kind::Spoiler)n.number=++serial;
                for(size_t j=open.pos+1;j<parts.size();++j)n.children.push_back(std::move(parts[j]));
                parts.resize(open.pos);parts.push_back(std::move(n));
            }else{
                Kind k=token=="||"?Kind::Spoiler:token=="=="?Kind::Mark:token=="++"?Kind::Underline:
                       token=="^"?Kind::Super:token=="~"?Kind::Sub:Kind::Math;
                if(stack.size()<12&&!(b<t.size()&&t[b].isSpace())&&
                   (stack.empty()||stack.back().token!=token))
                    stack.push_back({token,parts.size(),k});
                parts.push_back({Kind::Text,token});
            }
        }
        if(start<t.size())parts.push_back({Kind::Text,t.mid(start)});
    }
    parent.children=std::move(parts);
}

struct Reader {
    int count=0,serial=0,footnotes=0;
    bool limited=false;
    Node read(cmark_node *src,int depth=0){
        if(depth>32||++count>3072){limited=true;return {};}
        Node n;
        auto type=cmark_node_get_type(src);
        QByteArrayView name(cmark_node_get_type_string(src));
        auto literal=[&]{return QString::fromUtf8(cmark_node_get_literal(src));};
        if(name=="table"){
            n.kind=Kind::Table;
            int cols=cmark_gfm_extensions_get_table_columns(src);
            if(cols>64||cols<1){limited=true;return {};}
            auto align=cmark_gfm_extensions_get_table_alignments(src);
            for(int i=0;i<cols;i++)n.meta+=QChar(align&&align[i]?align[i]:'l');
        }else if(name=="table_header")n.kind=Kind::Header;
        else if(name=="table_row")n.kind=Kind::Row;
        else if(name=="table_cell")n.kind=Kind::Cell;
        else if(name=="strikethrough")n.kind=Kind::Strike;
        else if(name=="tasklist"){n.kind=Kind::Task;n.number=cmark_gfm_extensions_get_tasklist_item_checked(src);}
        else switch(type){
        case CMARK_NODE_DOCUMENT:n.kind=Kind::Document;break;
        case CMARK_NODE_BLOCK_QUOTE:n.kind=Kind::Quote;break;
        case CMARK_NODE_LIST:
            n.kind=Kind::List;n.number=cmark_node_get_list_start(src);
            if(cmark_node_get_list_type(src)==CMARK_ORDERED_LIST)
                n.meta=cmark_node_get_list_delim(src)==CMARK_PAREN_DELIM?")":".";
            break;
        case CMARK_NODE_ITEM:n.kind=Kind::Item;break;
        case CMARK_NODE_PARAGRAPH:n.kind=Kind::Paragraph;break;
        case CMARK_NODE_HEADING:n.kind=Kind::Heading;n.number=cmark_node_get_heading_level(src);break;
        case CMARK_NODE_THEMATIC_BREAK:n.kind=Kind::Rule;break;
        case CMARK_NODE_CODE_BLOCK:
            n.kind=Kind::CodeBlock;n.text=literal();
            n.meta=QString::fromUtf8(cmark_node_get_fence_info(src)).simplified().section(' ',0,0).left(32);
            break;
        case CMARK_NODE_TEXT:n.text=literal();break;
        case CMARK_NODE_CODE:n.kind=Kind::Code;n.text=literal();break;
        case CMARK_NODE_HTML_INLINE:case CMARK_NODE_HTML_BLOCK:n.kind=Kind::Literal;n.text=literal();break;
        case CMARK_NODE_SOFTBREAK:case CMARK_NODE_LINEBREAK:n.kind=Kind::Break;break;
        case CMARK_NODE_EMPH:n.kind=Kind::Italic;break;
        case CMARK_NODE_STRONG:n.kind=Kind::Bold;break;
        case CMARK_NODE_LINK:n.kind=Kind::Link;n.meta=safeLink(QString::fromUtf8(cmark_node_get_url(src)));break;
        case CMARK_NODE_IMAGE:n.kind=Kind::Image;break; // Only the alt text enters the tree.
        case CMARK_NODE_FOOTNOTE_DEFINITION:n.kind=Kind::Footnote;n.number=++footnotes;break;
        case CMARK_NODE_FOOTNOTE_REFERENCE:n.kind=Kind::Reference;n.text=literal();break;
        default:n.kind=Kind::Literal;n.text=literal();
        }
        for(auto c=cmark_node_first_child(src);c&&!limited;c=cmark_node_next(c))
            n.children.push_back(read(c,depth+1));
        if(!limited&&!n.children.empty()&&(n.kind==Kind::Paragraph||n.kind==Kind::Heading||
           n.kind==Kind::Cell||n.kind==Kind::Bold||n.kind==Kind::Italic||n.kind==Kind::Strike||n.kind==Kind::Link))
            extras(n,serial);
        return n;
    }
};
static int treeCost(const Node &n){
    int bytes=int(n.children.capacity()*sizeof(Node))+int(n.text.capacity()+n.meta.capacity())*2;
    for(const auto &child:n.children)bytes+=treeCost(child);
    return bytes;
}
static quint64 parses=0;
quint64 parseCount(){return parses;}
Tree parse(const QString &source){
    // UI thread only. Shared ownership keeps visible entries alive on eviction.
    static QCache<QString,Tree> cache(32*1024*1024);
    if(auto found=cache.object(source))return *found;
    ++parses;
    auto root=std::make_shared<Node>();
    Reader reader;
    // The wire limit is 2000 Unicode scalars. Bound parser work even for
    // malformed local history, especially GFM's implicit empty table cells.
    if(source.size()>4000)reader.limited=true;
    int quotes=0,pipes=0;
    for(int i=0;i<source.size()&&!reader.limited;i++){
        if(source[i]=='\n'){quotes=0;pipes=0;}
        if(source[i]=='|'&&++pipes>128)reader.limited=true;
        if(source[i]=='>'&&++quotes>64)reader.limited=true;
    }
    if(!reader.limited){
        static const bool init=[](){cmark_gfm_core_extensions_ensure_registered();return true;}();
        Q_UNUSED(init);
        auto p=cmark_parser_new(CMARK_OPT_VALIDATE_UTF8|CMARK_OPT_FOOTNOTES|CMARK_OPT_STRIKETHROUGH_DOUBLE_TILDE);
        for(auto ext:{"table","autolink","strikethrough","tasklist"})
            cmark_parser_attach_syntax_extension(p,cmark_find_syntax_extension(ext));
        auto bytes=source.toUtf8();cmark_parser_feed(p,bytes.constData(),bytes.size());
        auto tree=cmark_parser_finish(p);
        *root=reader.read(tree);
        cmark_node_free(tree);cmark_parser_free(p);
    }
    if(reader.limited)*root=Node{Kind::Literal,source.left(4000)};
    if(source.size()<=4000)cache.insert(source,new Tree(root),512+source.size()*2+treeCost(*root));
    return root;
}
}
