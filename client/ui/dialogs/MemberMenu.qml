import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"

Popup {
    id: memberMenu
    parent:Overlay.overlay;width:288;padding:12;modal:true
    property string targetId:""
    readonly property var who:people.concat(offlineNames).find(p=>p.id===targetId)||({})
    readonly property bool blocked:bans.includes(targetId)
    readonly property bool manage:admin&&!who.creator&&(creator||!who.admin)
    function act(op,value=false){
        close()
        if(admin&&who.id&&who.id!==me&&!who.creator)hub.send({op:op,target:targetId,value:value})
    }
    background:Rectangle {color:surface;radius:15;border.color:line;Snowfall {}}
    contentItem:ColumnLayout {
        spacing:7
        LabelText {text:memberMenu.who.name||memberMenu.targetId;Layout.fillWidth:true;font.bold:true;color:nickColor(memberMenu.targetId)}
        LabelText {text:"Регистрация   ·   "+memberDate(memberMenu.who.created);color:win.dim;font.pixelSize:13}
        LabelText {text:memberMenu.who.away?"Был в сети   ·   "+memberDate(memberMenu.who.lastSeen,true):"Сейчас в сети";color:memberMenu.who.away?win.dim:positive;font.pixelSize:13}
        RemoteButton {
            Layout.fillWidth:true
            text:win.localMuted(memberMenu.targetId)?"Включить звук для меня":"Отключить звук для меня"
            onClicked:{hub.muteUser(memberMenu.targetId,!win.localMuted(memberMenu.targetId));muteRevision++;memberMenu.close()}
        }
        RemoteButton {visible:memberMenu.manage&&!memberMenu.blocked;Layout.fillWidth:true;text:"Ограничения";onClicked:{limitDialog.uid=memberMenu.targetId;memberMenu.close();moderationInfo="";limitDialog.open()}}
        RemoteButton {visible:memberMenu.manage&&!memberMenu.who.admin;Layout.fillWidth:true;text:"Удалить аккаунт";danger:true;onClicked:{deleteDialog.ask("deleteAccount",memberMenu.targetId);memberMenu.close()}}
        RemoteButton {visible:memberMenu.manage&&!memberMenu.who.away&&!memberMenu.blocked;Layout.fillWidth:true;text:"Отключить от сервера";onClicked:memberMenu.act("kick")}
        RemoteButton {visible:memberMenu.manage;Layout.fillWidth:true;danger:!memberMenu.blocked
            text:memberMenu.blocked?"Разблокировать":"Заблокировать"
            onClicked:memberMenu.act(memberMenu.blocked?"unban":"ban")}
    }
}
