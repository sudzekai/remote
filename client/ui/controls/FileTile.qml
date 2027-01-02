import QtQuick
import QtMultimedia
import QtQuick.Controls.Basic
import QtQuick.Layouts

Rectangle {
    id:tile;required property var file
    property var gallery:[]
    property int place:0
    DownloadState {id:download;file:tile.file}
    readonly property var job:download.job
    readonly property bool missing:!!file.removed||job.state==="removed"
    readonly property bool ready:job.state==="ready"
    readonly property bool visual:media(file)&&!missing
    readonly property bool active:job.state==="queued"||job.state==="active"||job.state==="waiting"
    radius:12;color:tint
    LabelText {visible:tile.missing;anchors.centerIn:parent;text:"Вложение удалено";color:win.dim}
    readonly property real ratio:poster.implicitHeight>0&&poster.implicitWidth>0?poster.implicitWidth/poster.implicitHeight:16/9
    Cover {id:poster;anchors.fill:parent;visible:tile.visual
        sourceSize.width:Math.max(256,Math.ceil(width*Screen.devicePixelRatio/128)*128)
        fillMode:{
            const relative=tile.ratio*height/Math.max(1,width)
            return tile.gallery.length>1&&Math.min(relative,1/relative)>=.85?Image.PreserveAspectCrop:Image.PreserveAspectFit
        }
        posterId:tile.file.kind==="video"?tile.file.file||"":""
        localVideo:posterId?tile.job.url||"":""
        mediaSource:!visible?"":posterId?stillImage:tile.job.url||""}
    Ring {visible:!tile.missing&&(!tile.visual||!tile.ready||tile.file.kind==="video")
        x:tile.visual?(parent.width-width)/2:8;anchors.verticalCenter:parent.verticalCenter;kind:tile.file.kind;filename:tile.file.filename||"";job:tile.job}
    MouseArea {anchors.fill:parent;enabled:!tile.missing;acceptedButtons:Qt.LeftButton|Qt.RightButton;cursorShape:Qt.PointingHandCursor
        onClicked:mouse=>{
            if(!tile.ready)hub.fetchFile(tile.file,tile.active?"pause":"get")
            else if(mouse.button===Qt.RightButton)mediaMenu.at(tile.file,mapToItem(Overlay.overlay,mouse.x,mouse.y))
            else if(tile.visual)viewer.show(tile.gallery,tile.place)
            else hub.fetchFile(tile.file,"open")
        }
    }
    RowLayout {anchors.fill:parent;anchors.leftMargin:tile.visual?6:58;anchors.rightMargin:6
        visible:!tile.missing&&(!tile.visual||!tile.ready)
        ColumnLayout {Layout.fillWidth:true;spacing:2;Layout.alignment:Qt.AlignBottom;Layout.bottomMargin:tile.visual?5:9
            RowLayout {visible:!tile.visual;Layout.fillWidth:true
                LabelText {Layout.maximumWidth:Math.max(28,tile.width-208);text:tile.file.filename||"";elide:Text.ElideMiddle}
                LabelText {color:win.dim;visible:!tile.active;text:"· "+bytes(tile.file.size||0)}
                Item {Layout.fillWidth:true}
            }
            LabelText {visible:!tile.ready;Layout.fillWidth:true;color:tile.job.error?negative:win.dim;font.pixelSize:12
                text:tile.active?bytes(tile.job.done)+" / "+bytes(tile.file.size)+" · "+Math.floor(tile.job.done*100/tile.file.size)+"%":tile.job.state==="paused"?"Продолжить · "+bytes(tile.job.done):tile.job.error?"Повторить · "+tile.job.error:"Скачать"}
            Loader {active:tile.file.kind==="audio"&&tile.ready;Layout.fillWidth:true
                sourceComponent:RowLayout {
                    MediaPlayer {id:song;source:tile.job.url||"";audioOutput:AudioOutput {volume:master.value/100}}
                    ToolIcon {glyph:song.playing?"\uf4c3":"\uf4f4";hint:song.playing?"Пауза":"Слушать";onClicked:song.playing?song.pause():song.play()}
                    Level {Layout.fillWidth:true;to:Math.max(1,song.duration);value:song.position;onMoved:song.position=value}
                }
            }
        }
        ToolIcon {visible:(tile.active||tile.job.state==="paused")&&tile.width>185
            hint:tile.active?"Приостановить":"Продолжить";glyph:tile.active?"\uf4c3":"\uf4f4"
            onClicked:hub.fetchFile(tile.file,tile.active?"pause":"get")}
        ToolIcon {visible:(tile.active||tile.job.state==="paused"||tile.job.state==="error");glyph:"\uf659";hint:"Отменить скачивание";onClicked:hub.fetchFile(tile.file,"cancel")}
        ToolIcon {visible:tile.ready&&!tile.visual;glyph:"\uf3d8";hint:"Открыть папку";onClicked:hub.openDownloads()}
    }
}
