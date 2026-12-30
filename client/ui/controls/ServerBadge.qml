import QtQuick
import QtQuick.Controls.Basic

Rectangle {
    required property var entry
    width:42;height:42;radius:12;color:Qt.alpha(win.accent,0.17)
    SnowCap {raised:true}
    LabelText {anchors.centerIn:parent;visible:!parent.entry.icon;text:(parent.entry.name||"?").slice(0,1).toUpperCase();font.pixelSize:19;color:accent;font.bold:true}
    Image {anchors.fill:parent;cache:false;source:visible?hub.imageUrl(parent.entry.icon?hub.roundAvatar(parent.entry.icon):""):"";mipmap:true}
}
