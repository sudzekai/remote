import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"

Window {
    id: toast
    title:"Remote · Сообщение";transientParent:null
    flags:Qt.Tool|Qt.FramelessWindowHint|Qt.WindowStaysOnTopHint|Qt.WindowDoesNotAcceptFocus
    color:"transparent";width:348;height:112
    property string author:""
    property string preview:""
    property string room:""
    property string sender:""
    property string mid:""
    property bool mention:false
    function present(msg,tag){
        room=msg.serverId||win.activeId;author=msg.name;preview=messagePreview(msg.text||msg.filename||"Вложение");sender=msg.id;mid=msg.mid||"";mention=tag
        visible=true;place();dismiss.restart()
    }
    function place(){if(visible)hub.keepOverlay(toast,toastCorner%2,toastCorner<2?0:100,false)}
    Connections {target:win;function onToastCornerChanged(){toast.place()}}
    Timer {id:dismiss;interval:5500;onTriggered:toast.hide()}
    Rectangle {
        anchors.fill:parent;anchors.margins:4;radius:15;color:surface
        border.color:toast.mention?accent:line
        RowLayout {
            anchors.fill:parent;anchors.margins:14;spacing:12
            Photo {uid:toast.sender;nick:toast.author;highlight:false;Layout.preferredWidth:40;Layout.preferredHeight:40}
            ColumnLayout {
                Layout.fillWidth:true;Layout.minimumWidth:0;spacing:3
                LabelText {text:(toast.mention?"Упоминание · ":"")+win.roomTitle(toast.room)+" · "+win.chatTitle(toast.room);color:win.dim;font.pixelSize:12;Layout.fillWidth:true;Layout.minimumWidth:0}
                LabelText {text:toast.author;color:nickColor(toast.sender);font.bold:true;Layout.fillWidth:true;Layout.minimumWidth:0}
                LabelText {text:toast.preview;wrapMode:Text.Wrap;maximumLineCount:2;Layout.fillWidth:true;Layout.minimumWidth:0}
            }
        }
        MouseArea {anchors.fill:parent;cursorShape:Qt.PointingHandCursor;onClicked:{
            toast.hide()
            if(win.visibility===Window.Minimized)win.showNormal();else win.show()
            win.raise();win.requestActivate();win.viewRoom(toast.room,toast.mid)
        }}
        ToolIcon {anchors.right:parent.right;anchors.top:parent.top;anchors.margins:5;glyph:"\uf659";hint:"Закрыть";implicitHeight:26;size:14;onClicked:toast.hide()}
    }
}
