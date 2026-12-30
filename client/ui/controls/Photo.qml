import QtQuick
import QtQuick.Controls.Basic

Rectangle {
    required property string uid
    property string nick:uid
    property bool highlight:false
    property int initialSize:14
    color:tint;radius:width*.28;clip:true
    SnowCap {raised:true}
    Rectangle {anchors.fill:parent;z:5;visible:parent.highlight&&win.joined&&win.speakers.includes(parent.uid)
        border.color:positive;border.width:3;radius:parent.radius;color:"transparent"}
    LabelText {visible:!avatars[parent.uid];anchors.centerIn:parent;text:parent.nick.slice(0,1).toUpperCase();font.pixelSize:parent.initialSize;font.bold:true;color:nickColor(parent.uid)}
    Image {anchors.fill:parent;fillMode:Image.PreserveAspectCrop;cache:false;source:visible?hub.imageUrl(avatars[parent.uid]||""):"";mipmap:true}
}
