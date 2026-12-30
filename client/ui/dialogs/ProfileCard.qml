import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"

Popup {
    id: mini
    parent:Overlay.overlay;modal:true;focus:true;padding:14
    anchors.centerIn:parent;width:Math.min(372,win.width-24)
    onClosed:{uid="";cover=""}
    property string uid:""
    property string cover:""
    readonly property var user:win.profiles[uid]||({})
    readonly property bool personal:uid!==""
    readonly property color tint:personal?win.nickColor(uid):win.brandColor
    background:Rectangle {radius:19;color:win.surface;border.color:win.line}
    contentItem:ColumnLayout {
        spacing:13
        ServerHeader {
            Layout.fillWidth:true;Layout.preferredHeight:121
            title:mini.personal?(mini.user.name||mini.uid):win.serverName
            tint:mini.tint
            logo:!mini.visible?"":mini.personal?(win.avatars[mini.uid]||""):win.roomIcon
            banner:!mini.visible?"":mini.personal?mini.cover:win.roomBanner
        }
        RowLayout {
            Layout.fillWidth:true
            Rectangle {width:8;height:8;radius:4;color:mini.personal&&mini.user.away?win.dim:win.positive}
            LabelText {Layout.fillWidth:true;color:win.dim;font.pixelSize:13
                text:mini.personal?(mini.user.away?"Не в сети":"В сети"):(win.people.length+" в сети · "+(win.people.length+win.offlineNames.length)+" участников")}
            LabelText {visible:mini.personal;color:mini.tint;font.bold:true;text:mini.user.creator?"Создатель":mini.user.admin?"Администратор":"Участник";font.pixelSize:12}
        }
        Rectangle {
            Layout.fillWidth:true;implicitHeight:details.implicitHeight+26;radius:12;color:win.input
            ColumnLayout {
                id:details;anchors.fill:parent;anchors.margins:13;spacing:12
                StatLine {visible:!mini.personal;caption:"Текущий звонок";value:win.callStats.active?win.clockText(win.callDuration):"Нет звонка";tone:win.callStats.active?win.positive:win.dim}
                StatLine {caption:mini.personal?"В голосовом":"Всего в голосовом"
                    value:win.clockText(Math.floor((mini.personal?(mini.user.voiceMs||0):(win.callStats.totalMs||0))/1000)+(!mini.personal||mini.user.voice?win.liveSeconds:0))}
                StatLine {caption:"Сообщения";value:String(mini.personal?(win.sentCounts[mini.uid]??mini.user.messages??0):win.roomMessages)}
                StatLine {visible:mini.personal;caption:"Регистрация";value:win.memberDate(mini.user.created)}
                StatLine {visible:mini.personal;caption:"Последний онлайн";value:mini.user.away?win.memberDate(mini.user.lastSeen,true):"Сейчас"}
            }
        }
        RemoteButton {highContrast:true;text:"Закрыть";Layout.fillWidth:true;onClicked:mini.close()}
    }
}
