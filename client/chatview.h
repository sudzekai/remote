#pragma once
#include "markdown.h"
#include <QQuickPaintedItem>
#include <QImage>

namespace Chat {
class ChatView : public QQuickPaintedItem {
    Q_OBJECT
    Q_PROPERTY(QString source READ source WRITE setSource NOTIFY changed)
    Q_PROPERTY(QVariantMap styleColors READ palette WRITE setPalette NOTIFY paletteChanged)
    Q_PROPERTY(QVariantMap members READ members WRITE setMembers NOTIFY membersChanged)
    Q_PROPERTY(qreal offset READ offset WRITE setOffset NOTIFY offsetChanged)
    Q_PROPERTY(QString hoveredLink READ hoveredLink NOTIFY hoverChanged)
    Q_PROPERTY(QString plain READ plain NOTIFY layoutChanged)
public:
    explicit ChatView(QQuickItem *parent=nullptr);
    ~ChatView() override;
    QString source()const{return text;}
    QVariantMap palette()const{return colors;}
    QVariantMap members()const{return users;}
    qreal offset()const{return top;}
    QString hoveredLink()const{return hovered;}
    QString plain()const;
    void setSource(const QString &);
    void setMembers(const QVariantMap &);
    void setPalette(const QVariantMap &);
    void setOffset(qreal);
    void paint(QPainter *) override;
    void updatePolish() override;
    void geometryChange(const QRectF &,const QRectF &) override;
    void mousePressEvent(QMouseEvent *) override;
    void mouseMoveEvent(QMouseEvent *) override;
    void mouseReleaseEvent(QMouseEvent *) override;
    void mouseDoubleClickEvent(QMouseEvent *) override;
    void hoverMoveEvent(QHoverEvent *) override;
    void hoverLeaveEvent(QHoverEvent *) override;
    void keyPressEvent(QKeyEvent *) override;
    void wheelEvent(QWheelEvent *) override;
signals:
    void changed();
    void membersChanged();
    void paletteChanged();
    void offsetChanged();
    void hoverChanged();
    void layoutChanged();
    void openLink(QString url);
    void copied();
private:
    void itemChange(ItemChange, const ItemChangeData &) override;
    void drawPage(QPainter *);
    void rebuild();
    QImage frame;
    struct Page;
    std::unique_ptr<Page> page;
    Tree tree;
    QString text,hovered;
    QVariantMap colors,users;
    QSet<int> revealed;
    qreal top=0,dragX=0;
    int anchor=-1,cursor=-1,drag=-1;
    QPointF pressed;
    bool pending=false;
    void invalidate();
};
}
