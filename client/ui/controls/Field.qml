import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

TextField {
    id: f
    implicitHeight: 46; Layout.fillWidth: true; leftPadding: 14
    color: ink; selectionColor: win.brandColor; placeholderTextColor: win.dim
    font.pixelSize: 15; selectByMouse: true
    background: Rectangle { radius: 10; color: win.input; border.color: f.activeFocus ? accent : line;SnowCap {} }
}
