#pragma once
#include <QString>
#include <QVariantMap>
#include <memory>
#include <vector>

namespace Chat {
enum class Kind {
    Document, Paragraph, Heading, Rule, Quote, List, Item, Task, CodeBlock,
    Table, Header, Row, Cell, Footnote, Reference, Text, Break, Literal,
    Bold, Italic, Underline, Strike, Code, Link, Image, Mark, Super, Sub, Math, Spoiler
};
struct Node {
    Kind kind = Kind::Text;
    QString text, meta;
    int number = 0;
    std::vector<Node> children;
};
using Tree = std::shared_ptr<const Node>;
Tree parse(const QString &source);
QString safeLink(const QString &target);
bool mentioned(const QString &source,const QVariantMap &members,const QString &self);
struct Mention { int length=0; QString id,name,color; };
Mention lookup(const QString &text,int at,const QVariantMap &members);
quint64 parseCount();
}
