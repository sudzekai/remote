import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"

Popup {
    id: updateDialog
    anchors.centerIn:Overlay.overlay;modal:true;width:Math.min(win.width-40,820);height:Math.min(win.height-40,720);padding:26
    background:Rectangle {color:surface;radius:16;border.color:line;Snowfall {}}
    contentItem:ColumnLayout {
        spacing:16
        LabelText {text:"Remote  "+updates.version;font.pixelSize:21;font.bold:true}
        LabelText {text:updates.status||"Проверка обновлений при запуске";Layout.fillWidth:true;wrapMode:Text.Wrap;color:win.dim}
        LabelText {text:"Список изменений";font.weight:Font.DemiBold}
        Flickable {
            Layout.fillWidth:true;Layout.fillHeight:true;clip:true;contentHeight:changeLog.height
            ScrollBar.vertical:ScrollBar {}
            LabelText {id:changeLog;width:parent.width-14;text:updates.notes;textFormat:Text.MarkdownText;wrapMode:Text.Wrap}
        }
        LabelText {visible:!!updates.available;Layout.fillWidth:true;wrapMode:Text.Wrap
            text:"После загрузки Remote перезапустится. Текущий звонок завершится. Аккаунты и настройки сохранятся."}
        RowLayout {
            RemoteButton {text:"Проверить";enabled:!updates.busy;onClicked:updates.check()}
            Item {Layout.fillWidth:true}
            RemoteButton {text:"Закрыть";onClicked:updateDialog.close()}
            RemoteButton {visible:!!updates.available;main:true;enabled:!updates.busy;text:"Установить";onClicked:updates.install()}
        }
    }
}
