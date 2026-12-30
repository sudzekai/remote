import QtQuick
import QtQuick.Controls.Basic

ToolIcon {
    glyph:"\uf3e2"
    hint:updates.available?"Настройки · Доступно обновление":"Настройки"
    onClicked:soundDialog.open()
    Rectangle {
        visible:!!updates.available;z:3
        width:12;height:12;radius:6;color:win.accent;border.color:win.surface;border.width:2
        anchors.top:parent.top;anchors.right:parent.right;anchors.margins:1
    }
}
