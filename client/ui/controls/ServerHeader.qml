import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

Rectangle {
    id:headerCard
    SnowCap {raised:true}
    required property string title
    required property string logo
    required property string banner
    property color tint:win.brandColor
    property color backgroundTint:tint
    radius:14;color:Qt.darker(headerCard.backgroundTint,1.6);clip:true
    gradient:Gradient {
        orientation:Gradient.Horizontal
        GradientStop {position:0;color:Qt.darker(headerCard.backgroundTint,1.4)}
        GradientStop {position:1;color:Qt.lighter(headerCard.backgroundTint,1.1)}
    }
    Image {
        anchors.fill:parent;mipmap:true
        cache:false;source:visible?hub.imageUrl(headerCard.banner&&width>0&&height>0?hub.roundBanner(headerCard.banner,Math.round(width),Math.round(height),headerCard.radius):""):""
    }
    Rectangle {
        anchors.fill:parent;radius:parent.radius
        gradient:Gradient {
            GradientStop {position:0;color:"#050d0924"}
            GradientStop {position:1;color:"#ea110e26"}
        }
    }
    RowLayout {
        anchors.left:parent.left;anchors.right:parent.right;anchors.bottom:parent.bottom;anchors.margins:12;spacing:10
        Rectangle {
            Layout.preferredWidth:44;Layout.preferredHeight:44;radius:13;color:headerCard.tint
    SnowCap {raised:true}
            LabelText {anchors.centerIn:parent;visible:!headerCard.logo;text:headerCard.title.slice(0,1).toUpperCase();font.pixelSize:21;font.bold:true;color:"white"}
            Image {anchors.fill:parent;cache:false;source:visible?hub.imageUrl(headerCard.logo):"";mipmap:true}
        }
        LabelText {text:headerCard.title;Layout.fillWidth:true;font.pixelSize:17;font.bold:true;color:"white";wrapMode:Text.Wrap;maximumLineCount:2;elide:Text.ElideRight;textFormat:Text.PlainText}
    }
}
