import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"

ColumnLayout {
    id: rail
    required property var entries
    required property string selectedRoom
    property bool managing:false
    property var icons:({})
    property var colors:({})
    signal activate(string room)
    signal profile(string room)
    signal menuRequested()
    signal createRequested()
    signal reordered(var items)
    readonly property int side:36+win.density*4
    Layout.preferredWidth:side+10
    Layout.maximumWidth:side+10
    Layout.fillHeight:true
    spacing:7

    function moveRoom(id,to){
        const copy=entries.slice()
        const from=copy.findIndex(e=>e.id===id)
        if(from<0||to<0||to>=copy.length||to===from)return
        copy.splice(to,0,copy.splice(from,1)[0])
        reordered(copy)
    }
    component Square:Button {
        Layout.alignment:Qt.AlignHCenter
        implicitWidth:rail.side;implicitHeight:rail.side
        padding:0;hoverEnabled:true
        background:Rectangle {radius:10;color:parent.hovered?win.hover:win.surface;border.color:parent.visualFocus?win.accent:win.line}
        HoverHandler {cursorShape:Qt.PointingHandCursor}
        ToolTip.visible:hovered
        ToolTip.delay:450
        ToolTip.text:Accessible.name
    }
    Square {
        visible:!rail.managing
        Accessible.name:"Меню Remote"
        contentItem:Image {source:"qrc:/remote.png";fillMode:Image.Pad;sourceSize:Qt.size(26,26);mipmap:true}
        onClicked:rail.menuRequested()
    }
    Rectangle {visible:!rail.managing;Layout.alignment:Qt.AlignHCenter;implicitWidth:32;implicitHeight:1;color:win.line}
    ListView {
        id:list;objectName:rail.managing?"adminServerList":"userServerList"
        Layout.fillHeight:true;Layout.fillWidth:true
        topMargin:4;bottomMargin:4;clip:true;model:rail.entries;spacing:4+win.density*2
        property int destination:-1
        property real pointer:0
        property string draggingId:""
        function locate(){
            destination=Math.max(0,Math.min(count-1,Math.floor((pointer+contentY-originY)/(rail.side+spacing))))
        }
        Timer {
            running:!!list.draggingId;repeat:true;interval:24
            onTriggered:{
                const step=list.pointer<22?-8:list.pointer>list.height-22?8:0
                if(step){
                    list.contentY=Math.max(list.originY-list.topMargin,Math.min(list.originY+list.contentHeight+list.bottomMargin-list.height,list.contentY+step))
                    list.locate()
                }
            }
        }
        delegate:Item {
            id:row
            required property int index
            required property var modelData
            width:list.width;height:rail.side
            readonly property bool moving:list.draggingId===modelData.id
            readonly property bool chosen:rail.selectedRoom===modelData.id
            readonly property string icon:rail.icons[modelData.id]||modelData.preview||modelData.icon||""
            z:moving?5:0
            Rectangle {
                visible:!!list.draggingId&&list.destination===row.index&&!row.moving
                height:3;radius:2;width:parent.width-10;x:5;color:win.accent
                y:row.index>list.currentIndex?parent.height+1:-4
            }
            Rectangle {
                id:tile
                width:rail.side;height:width;x:5;radius:10
                y:row.moving?list.pointer+list.contentY-row.y-height/2:0
                opacity:row.moving?0.86:1
                color:row.icon?win.surface:win.profilePalette[(rail.colors[row.modelData.id]??row.modelData.color??0)-1]||win.brandColor
                LabelText {
                    visible:!row.icon;anchors.centerIn:parent;font.pixelSize:18;font.bold:true
                    color:tile.color.r*.299+tile.color.g*.587+tile.color.b*.114>.61?"#17171b":"#ffffff"
                    text:Array.from(row.modelData.name||"?")[0].toUpperCase()
                }
                Image {
                    anchors.fill:parent;visible:!!row.icon;mipmap:true
                    source:row.icon?hub.imageUrl(hub.roundBanner(row.icon,rail.side,rail.side,10)):""
                }
                Rectangle {anchors.fill:parent;radius:10;color:hit.containsMouse?"#22ffffff":"transparent"}
                Rectangle {
                    anchors.fill:parent;anchors.margins:-2;radius:12;color:"transparent"
                    border.width:row.chosen?2:0;border.color:win.accent
                }
                Rectangle {
                    visible:row.modelData.unread>0
                    x:-4;y:parent.height-height+3;width:countLabel.text.length>2?26:19;height:width;radius:width/2
                    color:row.modelData.mentions?"#db3455":"#6351d6";border.width:2;border.color:win.color
                    LabelText {id:countLabel;anchors.centerIn:parent;text:row.modelData.unread>99?"99+":String(row.modelData.unread||0);font.pixelSize:10;font.bold:true;color:"white"}
                }
                ToolTip.visible:hit.containsMouse&&!list.draggingId
                ToolTip.text:row.modelData.name
                ToolTip.delay:320
            }
            MouseArea {
                id:hit;anchors.fill:parent;hoverEnabled:true;preventStealing:true
                cursorShape:row.moving?Qt.ClosedHandCursor:Qt.PointingHandCursor
                acceptedButtons:Qt.LeftButton|Qt.RightButton
                property real startY
                onPressed:mouse=>{startY=mapToItem(list,mouse.x,mouse.y).y}
                onPositionChanged:mouse=>{
                    if(!(pressedButtons&Qt.LeftButton))return
                    const pos=mapToItem(list,mouse.x,mouse.y).y
                    if(!row.moving&&Math.abs(pos-startY)<7)return
                    if(!row.moving){list.currentIndex=row.index;list.draggingId=row.modelData.id}
                    list.pointer=pos;list.locate()
                }
                onCanceled:list.draggingId=""
                onReleased:mouse=>{
                    if(row.moving){
                        const id=list.draggingId,to=list.destination
                        list.draggingId=""
                        rail.moveRoom(id,to)
                    }else if(containsMouse){
                        if(!rail.managing&&(mouse.button===Qt.RightButton||row.chosen))rail.profile(row.modelData.id)
                        else rail.activate(row.modelData.id)
                    }
                }
            }
        }
    }
    Square {
        visible:rail.managing
        Accessible.name:"Создать сервер"
        contentItem:LabelText {text:"+";font.pixelSize:25;color:win.accent;horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter}
        onClicked:rail.createRequested()
    }
}
