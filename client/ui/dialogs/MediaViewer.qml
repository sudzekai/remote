import QtQuick
import QtMultimedia
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"

Popup {
    id: viewer
    parent:Overlay.overlay;modal:true;focus:true;padding:0;width:win.width;height:win.height
    property var list:[]
    property int pos:0
    property real zoom:1
    property bool full:false
    property int prior
    readonly property var file:list[pos]||({})
    readonly property bool movie:file.kind==="video"
    readonly property string src:transfers[file.file]?.url||""
    function show(items,i){pos=i;list=items;zoom=1;open();contentItem.forceActiveFocus()}
    function step(d){pos=(pos+list.length+d)%list.length;zoom=1;contentItem.forceActiveFocus()}
    function expand(){if(!full){prior=win.visibility;win.showFullScreen()}else win.visibility=prior;full=!full}
    onClosed:{if(full)expand();list=[]}
    background:Rectangle {color:Qt.alpha(Qt.darker(dark?surface:ink,2),.93)}
    contentItem:Loader {
        active:viewer.visible
        focus:true
        sourceComponent:FocusScope {
        id:galleryStage;focus:true
        Keys.priority:Keys.BeforeItem
        Keys.onLeftPressed:viewer.step(-1)
        Keys.onRightPressed:viewer.step(1)
        Keys.onEscapePressed:viewer.close()
        MouseArea {anchors.fill:parent;onClicked:viewer.close()}
        Flickable {
            id:pan;anchors.fill:parent;anchors.margins:viewer.full?0:60;clip:true
            contentWidth:width*viewer.zoom;contentHeight:height*viewer.zoom
            boundsBehavior:Flickable.StopAtBounds
            Image {id:photo;visible:!viewer.movie;width:pan.contentWidth;height:pan.contentHeight
                cache:false;source:visible?hub.imageUrl(viewer.src):"";asynchronous:true;fillMode:Image.PreserveAspectFit;autoTransform:true}
            VideoOutput {id:movieView;visible:viewer.movie;width:pan.width;height:pan.height}
            MouseArea {width:pan.contentWidth;height:pan.contentHeight
                onWheel:e=>{if(!viewer.movie)viewer.zoom=Math.max(1,Math.min(6,viewer.zoom+Math.sign(e.angleDelta.y)*.25))}
                onClicked:m=>{
                    if(viewer.movie){
                        const rect=movieView.contentRect
                        if(m.x<rect.x||m.x>rect.x+rect.width||m.y<rect.y||m.y>rect.y+rect.height)viewer.close()
                        else player.playing?player.pause():player.play()
                    }else if(Math.abs(m.x-width/2)>photo.paintedWidth/2||Math.abs(m.y-height/2)>photo.paintedHeight/2)viewer.close()
                }
            }
        }
        LabelText {anchors.centerIn:parent;visible:!viewer.src;text:transfers[viewer.file.file]?.state==="removed"?"Вложение удалено":"Загрузка…";color:accent}
        MediaPlayer {id:player;source:viewer.movie?(transfers[viewer.file.file]?.url||""):"";autoPlay:true;videoOutput:movieView
            audioOutput:AudioOutput {id:soundtrack;volume:volumeSlider.value}
            onErrorOccurred:if(viewer.visible&&viewer.movie){viewer.close();notice="Ошибка воспроизведения"}}
        ToolIcon {anchors.right:parent.right;anchors.margins:10;anchors.top:parent.top;glyph:"\uf659";hint:"Закрыть";onClicked:viewer.close()}
        ToolIcon {visible:viewer.list.length>1;anchors.verticalCenter:parent.verticalCenter;glyph:"\uf284";hint:"Предыдущее вложение";onClicked:viewer.step(-1)}
        ToolIcon {visible:viewer.list.length>1;anchors.verticalCenter:parent.verticalCenter;anchors.right:parent.right;glyph:"\uf285";hint:"Следующее вложение";onClicked:viewer.step(1)}
        RowLayout {
            anchors.bottom:parent.bottom;anchors.horizontalCenter:parent.horizontalCenter;anchors.bottomMargin:9;width:viewer.movie?parent.width-64:implicitWidth
            ToolIcon {visible:viewer.movie;glyph:player.playing?"\uf4c3":"\uf4f4";hint:player.playing?"Пауза":"Воспроизвести";onClicked:player.playing?player.pause():player.play()}
            Level {visible:viewer.movie;Layout.fillWidth:true;to:Math.max(1,player.duration);value:player.position;onMoved:player.position=value}
            ToolIcon {visible:viewer.movie;glyph:soundtrack.muted?"\uf60c":"\uf610";hint:soundtrack.muted?"Включить звук":"Отключить звук";onClicked:soundtrack.muted=!soundtrack.muted}
            Level {id:volumeSlider;visible:viewer.movie;Layout.preferredWidth:110;from:0;to:1;value:master.value/100}
            RemoteButton {visible:viewer.movie;text:player.playbackRate+"×";onClicked:player.playbackRate=player.playbackRate>=2?.5:player.playbackRate+.25}
            ToolIcon {visible:viewer.movie;glyph:viewer.full?"\uf3de":"\uf3df";hint:viewer.full?"Свернуть":"На весь экран";onClicked:viewer.expand()}
            ToolIcon {visible:!viewer.movie;glyph:"\uf62d";hint:"Уменьшить";enabled:viewer.zoom>1;onClicked:viewer.zoom=Math.max(1,viewer.zoom-.5)}
            RemoteButton {visible:!viewer.movie;text:viewer.pos+1+" / "+viewer.list.length+"    "+Math.round(viewer.zoom*100)+"%";onClicked:viewer.zoom=1}
            ToolIcon {visible:!viewer.movie;glyph:"\uf62c";hint:"Увеличить";enabled:viewer.zoom<6;onClicked:viewer.zoom=Math.min(6,viewer.zoom+.5)}
        }
        }
    }
}
