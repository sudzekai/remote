import QtQuick
import QtQuick.Controls.Basic

Button {
    id: a
    property string symbol:""
    property bool main: false
    property bool danger: false
    implicitHeight: 39; leftPadding: 14; rightPadding: 14
    opacity: enabled ? 1 : .5
    contentItem: LabelText {
        leftPadding:a.symbol?22:0
        LabelText {anchors.left:parent.left;anchors.verticalCenter:parent.verticalCenter
            font.family:bootstrap.name;text:a.symbol;color:parent.color;font.pixelSize:16}
        text: a.text; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
        font.weight: Font.DemiBold
        color: a.main ? "white" : a.danger ? negative : ink
    }
    background: Rectangle {
        SnowCap {}
        radius: 10
        color: a.main ? (a.hovered ? Qt.lighter(win.brandColor,1.15) : win.brandColor) : a.hovered ? win.hover : tint
    }
    onPressed: forceActiveFocus()
}
