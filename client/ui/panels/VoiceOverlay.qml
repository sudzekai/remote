import QtQuick
import QtQuick.Controls.Basic
import "../controls"

Window {
    id: voiceOverlay
    transientParent:null;title:"Remote · Оверлей"
    flags:Qt.Tool|Qt.FramelessWindowHint|Qt.WindowStaysOnTopHint|Qt.WindowTransparentForInput|Qt.WindowDoesNotAcceptFocus
    color:"transparent";visible:overlayEnabled&&joined&&voicePeople.length>0
    width:262;height:Math.min(Screen.height-36,voicePeople.length*49+12)
    function place(){if(visible)hub.keepOverlay(voiceOverlay,win.overlayEdge,win.edgeOffset,true)}
    onVisibleChanged:if(visible)Qt.callLater(place)
    onHeightChanged:if(visible)Qt.callLater(place)
    Connections {
        target:win
        function onOverlayEdgeChanged(){voiceOverlay.place()}
        function onEdgeOffsetChanged(){voiceOverlay.place()}
    }
    Timer {interval:250;repeat:true;running:voiceOverlay.visible;onTriggered:voiceOverlay.place()}
    Column {
        anchors.fill:parent;anchors.margins:6;spacing:5
        Repeater {
            model:voiceOverlay.visible?voicePeople:[]
            Item {
                required property var modelData
                id:overlayRow
                width:250;height:44
                opacity:win.speakers.includes(modelData.id)?1:1-win.transparency/100
                layer.enabled:opacity<1
                Behavior on opacity {NumberAnimation {duration:100}}
                Row {
                    anchors.left:parent.left;anchors.verticalCenter:parent.verticalCenter;spacing:7
                    Photo {highlight:true;uid:overlayRow.modelData.id;nick:overlayRow.modelData.name;width:32;height:32}
                    LabelText {
                        anchors.verticalCenter:parent.verticalCenter
                        text:overlayRow.modelData.name;width:Math.min(implicitWidth,overlayRow.width-46-overlayIcons.width)
                        color:"white";style:Text.Outline;styleColor:"#b0000000";font.weight:Font.DemiBold
                    }
                    VoiceState {id:overlayIcons;anchors.verticalCenter:parent.verticalCenter;who:overlayRow.modelData;overlayMode:true}
                }
            }
        }
    }
}
