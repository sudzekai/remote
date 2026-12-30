import QtQuick
import QtQuick.Controls.Basic

CheckBox {
    id:box;spacing:9;padding:4;hoverEnabled:true
    indicator:Rectangle {
        x:box.leftPadding;y:(box.height-height)/2;implicitWidth:21;implicitHeight:21;radius:7
        color:box.checked?brandColor:input;border.width:2
        border.color:box.visualFocus||box.hovered?accent:box.checked?brandColor:line
        LabelText {anchors.centerIn:parent;visible:box.checked;text:"\uf633";font.family:bootstrap.name;color:"white"}
    }
    contentItem:LabelText {
        text:box.text;leftPadding:box.indicator.width+box.spacing
        verticalAlignment:Text.AlignVCenter;color:ink
    }
}
