import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"

Popup {
    id: limitDialog
    modal:true;width:510;anchors.centerIn:Overlay.overlay;padding:22
    property string uid:""
    background:Rectangle {color:surface;radius:18;border.color:line;Snowfall {}}
    contentItem:ColumnLayout {
        spacing:13
        LabelText {text:"Ограничения · @"+limitDialog.uid;font.pixelSize:20;font.bold:true;Layout.fillWidth:true}
        RowLayout {
            LabelText {text:"Срок";color:win.dim}
            Picker {id:limitDuration;Layout.fillWidth:true;model:["5 минут","1 час","24 часа","7 дней","30 дней","Бессрочно"]}
        }
        Repeater {
            model:features
            delegate:RowLayout {
                required property int index
                required property string modelData
                readonly property double until:restriction(limitDialog.uid,modelData)
                Layout.fillWidth:true
                ColumnLayout {
                    Layout.fillWidth:true;Layout.preferredWidth:226;spacing:2
                    LabelText {text:featureNames[index];font.bold:true}
                    LabelText {text:restrictionText(until);font.pixelSize:13;color:until?negative:win.dim}
                }
                Item {Layout.fillWidth:true}
                RemoteButton {visible:!!until;text:"Снять";onClicked:hub.send({op:"limit",target:limitDialog.uid,feature:modelData,seconds:0})}
                RemoteButton {text:until?"Изменить":"Ограничить";onClicked:hub.send({op:"limit",target:limitDialog.uid,feature:modelData,seconds:[300,3600,86400,604800,2592000,-1][limitDuration.currentIndex]})}
            }
        }
        LabelText {visible:!!moderationInfo;text:moderationInfo;Layout.fillWidth:true;color:accent}
        RemoteButton {text:"Готово";main:true;Layout.alignment:Qt.AlignRight;onClicked:limitDialog.close()}
    }
}
