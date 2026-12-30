import QtQuick
import QtQuick.Controls.Basic

MouseArea {
    required property var who
    anchors.fill:parent;acceptedButtons:Qt.LeftButton|Qt.RightButton
    enabled:!!who?.id&&!!win.profiles[who.id]
    cursorShape:Qt.PointingHandCursor
    onClicked:mouse=>{
        if(mouse.button===Qt.LeftButton){win.openProfile(who.id);return}
        if(who.id===me)return
        const pos=mapToItem(Overlay.overlay,mouse.x,mouse.y)
        memberMenu.targetId=who.id
        memberMenu.x=Math.max(8,Math.min(pos.x,win.width-memberMenu.width-8))
        memberMenu.y=Math.max(8,Math.min(pos.y,win.height-memberMenu.implicitHeight-8))
        memberMenu.open()
    }
}
