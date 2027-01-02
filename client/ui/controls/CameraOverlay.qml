import QtQuick
import QtMultimedia

Item {
    id:area
    required property string stream
    required property rect viewRect
    signal interacted()

    // Store fractions of the available travel so corners survive letterboxing and window resizing.
    readonly property rect bounds:viewRect.width>0&&viewRect.height>0?viewRect:Qt.rect(0,0,width,height)
    readonly property real margin:Math.min(10,bounds.width/12,bounds.height/12)
    readonly property real bottomInset:Math.min(Math.max(margin,54-(height-bounds.y-bounds.height)),bounds.height*0.18)
    readonly property real topInset:Math.min(Math.max(margin,54-bounds.y),bounds.height*0.18)
    readonly property real span:Math.max(0,bounds.width-2*margin)
    readonly property real rise:Math.max(0,bounds.height-topInset-bottomInset)
    readonly property real aspect:video.sourceRect.height>0&&video.sourceRect.width>0
        ?video.sourceRect.width/video.sourceRect.height:16/9
    readonly property real limit:Math.min(span*0.65,rise*aspect)
    readonly property real minimum:Math.min(120,limit)
    property var preview:null
    readonly property var layout:preview||win.cameraLayout

    function clamp(value,min,max){return Math.max(min,Math.min(value,max))}
    function fraction(distance,travel,fallback){
        return travel>0?clamp(distance/travel,0,1):fallback
    }
    function finish(){
        if(preview&&stream==="C"+win.focused)win.updateCameraLayout(preview)
        preview=null
    }

    Rectangle {
        id:frame
        objectName:"floatingCamera"
        width:area.clamp((area.layout.scale??0.28)*area.span,area.minimum,area.limit)
        height:width/area.aspect
        x:area.bounds.x+area.margin+area.clamp(area.layout.left??0,0,1)*(area.span-width)
        y:area.bounds.y+area.topInset+area.clamp(area.layout.down??1,0,1)*(area.rise-height)
        color:"#141418";clip:true
        VideoOutput {
            id:video;objectName:"overlayVideo"
            anchors.fill:parent
            fillMode:VideoOutput.PreserveAspectFit
            function bind(){
                hub.detachSink(videoSink)
                clearOutput()
                if(area.stream&&area.visible)hub.attach(area.stream,videoSink)
            }
            Component.onCompleted:bind()
            Component.onDestruction:if(hub)hub.detachSink(videoSink)
            Connections {target:area;function onStreamChanged(){video.bind()}}
        }
        Rectangle {
            anchors.fill:parent;color:"transparent";border.width:2
            border.color:mouse.containsMouse||mouse.pressed?win.accent:"#76ffffff"
        }
        MouseArea {
            id:mouse;anchors.fill:parent;hoverEnabled:true;preventStealing:true
            readonly property bool corner:mouseX>=width-26&&mouseY<=26
            property bool sizing:false
            property point start
            property rect initial
            cursorShape:(pressed?sizing:corner)?Qt.SizeBDiagCursor:pressed?Qt.ClosedHandCursor:Qt.OpenHandCursor
            onPressed:event=>{
                sizing=event.x>=width-26&&event.y<=26
                start=mapToItem(area,event.x,event.y)
                initial=Qt.rect(frame.x,frame.y,frame.width,frame.height)
                area.interacted()
            }
            onPositionChanged:event=>{
                area.interacted()
                if(!pressed||area.span<=0||area.rise<=0)return
                const pos=mapToItem(area,event.x,event.y)
                const dx=pos.x-start.x,dy=pos.y-start.y
                const w=sizing?area.clamp(initial.width+(dx-dy/area.aspect)/(1+1/(area.aspect*area.aspect)),area.minimum,area.limit):frame.width
                const h=w/area.aspect
                const x=initial.x+(sizing?0:dx)-area.bounds.x-area.margin
                const y=initial.y+(sizing?initial.height-h:dy)-area.bounds.y-area.topInset
                area.preview={
                    left:area.fraction(x,area.span-w,win.cameraLayout.left??0),
                    down:area.fraction(y,area.rise-h,win.cameraLayout.down??1),
                    scale:sizing?w/area.span:(win.cameraLayout.scale??0.28)
                }
            }
            onReleased:area.finish()
            onCanceled:area.preview=null
        }
        Rectangle {
            anchors.right:parent.right;anchors.top:parent.top;anchors.margins:4
            width:21;height:21;radius:6;color:"#bb151519"
            visible:mouse.containsMouse||mouse.pressed
            Text {anchors.centerIn:parent;text:"↗";color:"white";font.pixelSize:15}
        }
    }
}