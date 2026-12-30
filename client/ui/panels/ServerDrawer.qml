import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"

Drawer {
    id: serverDrawer
    width:350;height:win.height;edge:Qt.LeftEdge;interactive:connected&&!videoFull&&!adminPanel.visible
    background:Rectangle {color:surface;Snowfall {}}
    ColumnLayout {
        anchors.fill:parent;anchors.margins:20;spacing:14
        LabelText {text:"Мои серверы";font.pixelSize:23;font.bold:true}
        ListView {
            Layout.fillHeight:true;Layout.fillWidth:true;spacing:10;model:servers;clip:true
            delegate:Rectangle {
                width:ListView.view.width;height:70;radius:14;color:selected===index?tint:input
                RowLayout {
                    anchors.fill:parent;anchors.margins:10;spacing:10
                    ServerBadge {entry:modelData;MouseArea {anchors.fill:parent;cursorShape:Qt.PointingHandCursor;onClicked:goServer(index)}}
                    Item {
                        Layout.fillWidth:true;Layout.fillHeight:true
                        Column {
                            anchors.centerIn:parent;width:parent.width;spacing:4
                            LabelText {text:modelData.name;width:parent.width;font.bold:true}
                            LabelText {objectName:"serverAddress";text:modelData.addr;width:parent.width;color:win.dim;font.pixelSize:13}
                        }
                        MouseArea {anchors.fill:parent;onClicked:goServer(index)}
                    }
                    ToolIcon {glyph:"\uf5dd";hint:"Удалить из списка";danger:true;onClicked:{removeConfirm.idx=index;removeConfirm.open()}}
                }
            }
        }
        RemoteButton {symbol:"\uf64d";text:"Добавить сервер";Layout.fillWidth:true;main:true;onClicked:goServer(-1)}
        RemoteButton {text:"Remote Admin";Layout.fillWidth:true;onClicked:{serverDrawer.close();adminPanel.openPanel()}}
        RemoteButton {text:"Экран входа";Layout.fillWidth:true;onClicked:{serverDrawer.close();switchServer()}}
    }
}
