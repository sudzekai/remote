import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"

Popup {
    id: deleteDialog
    modal:true;anchors.centerIn:Overlay.overlay;width:442;padding:22
    property string operation:""
    property string key:""
    property string problem:""
    function ask(op,k){operation=op;key=k;problem="";verifyDelete.clear();open()}
    onClosed:verifyDelete.clear()
    background:Rectangle {color:surface;radius:18;border.color:line;Snowfall {}}
    contentItem:ColumnLayout {
        spacing:14
        LabelText {text:deleteDialog.operation==="deleteMessage"?"Удалить сообщение?":"Удалить аккаунт @"+deleteDialog.key+"?";font.pixelSize:19;font.bold:true;Layout.fillWidth:true;wrapMode:Text.Wrap}
        LabelText {Layout.fillWidth:true;wrapMode:Text.Wrap;color:win.dim;text:deleteDialog.operation==="deleteMessage"?"Сообщение и вложение исчезнут у всех участников.":"Профиль, аватар, сообщения и вложения на всех серверах этого API будут удалены без возможности восстановления."}
        Field {id:verifyDelete;visible:deleteDialog.operation!=="deleteMessage"
            placeholderText:deleteDialog.operation==="deleteSelf"?"Текущий пароль":"Введите логин для подтверждения"
            echoMode:deleteDialog.operation==="deleteSelf"?TextInput.Password:TextInput.Normal}
        LabelText {visible:!!deleteDialog.problem;Layout.fillWidth:true;color:negative;text:deleteDialog.problem}
        RowLayout {
            RemoteButton {text:"Отмена";onClicked:deleteDialog.close()}
            Item {Layout.fillWidth:true}
            RemoteButton {text:"Удалить";danger:true
                enabled:deleteDialog.operation==="deleteMessage"||(deleteDialog.operation==="deleteSelf"?verifyDelete.text.length>=8:verifyDelete.text===deleteDialog.key)
                onClicked:{
                    if(deleteDialog.operation==="deleteSelf"){
                        hub.send({op:"deleteSelf",password:verifyDelete.text});verifyDelete.clear()
                    }else{
                        hub.send({op:deleteDialog.operation,target:deleteDialog.key});deleteDialog.close()
                    }
                }
            }
        }
    }
}
