import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"

Popup {
    id: removeConfirm
    property int idx:-1;modal:true;anchors.centerIn:Overlay.overlay;padding:20
    background:Rectangle {radius:14;color:surface;Snowfall {}}
    contentItem:ColumnLayout{
        LabelText {text:"Удалить сервер из списка и забыть вход?"}
        RowLayout {
            RemoteButton {text:"Отмена";onClicked:removeConfirm.close()}
            RemoteButton {text:"Удалить";danger:true;onClicked:{removeServer(removeConfirm.idx);removeConfirm.close()}}
        }
    }
}
