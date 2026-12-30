import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

RowLayout {
    required property string caption
    required property string value
    property color tone:win.ink
    Layout.fillWidth:true;spacing:10
    LabelText {text:parent.caption;color:win.dim;Layout.fillWidth:true;font.pixelSize:13}
    LabelText {text:parent.value;color:parent.tone;font.weight:Font.DemiBold;font.pixelSize:13}
}
