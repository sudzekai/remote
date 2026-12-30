import QtQuick
import QtQuick.Controls.Basic
import "../controls"

Popup {
    id: mediaMenu
    parent:Overlay.overlay;modal:true;focus:true;padding:5;width:185
    property var file
    function at(f,pos){
        file=f;x=Math.max(6,Math.min(pos.x,win.width-width-6))
        y=Math.max(6,Math.min(pos.y,win.height-implicitHeight-6));open()
    }
    background:Rectangle {color:surface;border.color:line;radius:13;Snowfall {}}
    contentItem:RemoteButton {text:"Сохранить как…";onClicked:{mediaMenu.close();hub.fetchFile(mediaMenu.file,"save")}}
}
