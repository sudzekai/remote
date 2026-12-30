import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"

Popup {
    id: shareDialog

    anchors.centerIn:Overlay.overlay;modal:true;width:Math.min(win.width-60,758);height:Math.min(win.height-50,626);padding:22
    property var items:[]
    property bool screens:true
    property int selectedSource:-1
    property var pictures:({})
    readonly property var choices:items.filter(i=>i.screen===screens)
    function refresh(){
        items=hub.sources();pictures={};selectedSource=choices.length?choices[0].index:-1
        sourceGrid.positionViewAtBeginning()
    }
    function changeTab(isScreen){
        if(isScreen===screens)return
        screens=isScreen;selectedSource=choices.length?choices[0].index:-1
        sourceGrid.positionViewAtBeginning()
    }
    onClosed:{hub.cancelPreviews();items=[];pictures={};selectedSource=-1}
    Connections {
        target:hub
        function onSourcePreview(index,image){
            if(!shareDialog.visible)return
            const next=Object.assign({},shareDialog.pictures)
            next[index]=image
            shareDialog.pictures=next
        }
    }
    background:Rectangle{color:surface;radius:18;border.color:line;Snowfall {}}
    contentItem:ColumnLayout {
        spacing:13
        RowLayout {
            Layout.fillWidth:true
            LabelText {text:"Демонстрация экрана";font.pixelSize:22;font.bold:true;Layout.fillWidth:true}
            ToolIcon {glyph:"\uf659";hint:"Закрыть";implicitHeight:31;size:16;onClicked:shareDialog.close()}
        }
        RowLayout {
            Layout.fillWidth:true;spacing:8
            RemoteButton {text:"Экраны";main:shareDialog.screens;Layout.preferredWidth:116;onClicked:shareDialog.changeTab(true)}
            RemoteButton {text:"Окна";main:!shareDialog.screens;Layout.preferredWidth:116;onClicked:shareDialog.changeTab(false)}
            Item {Layout.fillWidth:true}
            ToolIcon {glyph:"\uf130";hint:"Обновить список";implicitHeight:36;size:16;onClicked:shareDialog.refresh()}
        }
        GridView {
            id:sourceGrid;Layout.fillWidth:true;Layout.fillHeight:true;clip:true
            model:shareDialog.choices;cellWidth:Math.floor((width-8)/3);cellHeight:161
            boundsBehavior:Flickable.StopAtBounds
            ScrollBar.vertical:ScrollBar {}
            LabelText {anchors.centerIn:parent;visible:!sourceGrid.count;text:"Нет доступных источников";color:win.dim}
            delegate:Rectangle {
                id:card;required property var modelData
                readonly property bool chosen:shareDialog.selectedSource===modelData.index
                width:sourceGrid.cellWidth-8;height:sourceGrid.cellHeight-9;radius:13
                color:chosen?Qt.alpha(accent,.13):hover.containsMouse?tint:input
                border.color:chosen?accent:hover.containsMouse?win.dim:line;border.width:chosen?2:1
                Component.onCompleted:if(shareDialog.pictures[modelData.index]===undefined)hub.previewSource(modelData.index)
                Rectangle {
                    anchors{top:parent.top;left:parent.left;right:parent.right;margins:7}
                    height:108;radius:8;color:"#131316"
                    Image {id:shot;anchors.fill:parent;anchors.margins:2;fillMode:Image.PreserveAspectFit;cache:false;source:visible?hub.imageUrl(shareDialog.pictures[card.modelData.index]||""):""}
                    LabelText {anchors.centerIn:parent;visible:shot.status!==Image.Ready;font.family:bootstrap.name;text:"\uf301";color:"#929198";font.pixelSize:24}
                    Rectangle {anchors.right:parent.right;anchors.top:parent.top;anchors.margins:6;visible:card.chosen;width:23;height:23;radius:12;color:accent
                        LabelText {anchors.centerIn:parent;font.family:bootstrap.name;text:"\uf26e";color:"white";font.pixelSize:17}}
                }
                LabelText {anchors{left:parent.left;right:parent.right;bottom:parent.bottom;margins:10}
                    text:card.modelData.title;font.pixelSize:13;font.weight:Font.DemiBold}
                MouseArea {id:hover;anchors.fill:parent;cursorShape:Qt.PointingHandCursor;hoverEnabled:true
                    onClicked:shareDialog.selectedSource=card.modelData.index
                    ToolTip.visible:containsMouse;ToolTip.delay:600;ToolTip.text:card.modelData.title}
            }
        }
        Rectangle {Layout.fillWidth:true;implicitHeight:1;color:line}
        RowLayout {
            Layout.fillWidth:true;spacing:12
            ColumnLayout {
                Layout.fillWidth:true;spacing:5
                LabelText {text:"Разрешение";color:win.dim;font.pixelSize:13}
                Picker {id:quality;model:["1080p","1440p","720p","540p"];Layout.fillWidth:true}
            }
            ColumnLayout {
                Layout.fillWidth:true;spacing:5
                LabelText {text:"Частота кадров";color:win.dim;font.pixelSize:13}
                Picker {id:frames;model:["60 FPS","30 FPS","24 FPS","15 FPS"];Layout.fillWidth:true}
            }
        }
        RowLayout {
            Layout.fillWidth:true
            RemoteCheck {id:systemAudio;text:"Передавать звук"}
            Item {Layout.fillWidth:true}
            RemoteButton {text:"Отмена";onClicked:shareDialog.close()}
            RemoteButton {text:"Начать показ";main:true;enabled:shareDialog.selectedSource>=0;onClicked:{
                notice="";metrics=""
                presenting=hub.share(shareDialog.selectedSource,parseInt(quality.currentText),parseInt(frames.currentText),systemAudio.checked)
                shareDialog.close()
            }}
        }
    }
}
