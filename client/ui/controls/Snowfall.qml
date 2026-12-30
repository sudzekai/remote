import QtQuick
import QtQuick.Controls.Basic

Item {
    id:sky
    anchors.fill:parent;anchors.margins:5;clip:true;enabled:false
    visible:win.winter&&win.visible&&!win.videoFull&&win.visibility!==Window.Minimized
    Repeater {
        model:sky.visible?Math.min(82,Math.ceil(sky.width*sky.height/11700)):0
        Rectangle {
            id:flake
            readonly property real scaleFactor:Math.random()
            readonly property real origin:Math.random()
            readonly property real phase:Math.random()
            property real pass:0
            readonly property real progress:(pass+phase)%1
            width:1.55+scaleFactor*2.7;height:width;radius:width/2
            color:win.snowColor;opacity:(win.dark?.18:.34)+.24*scaleFactor
            x:origin*sky.width+12*Math.sin(progress*11+phase*23)
            y:progress*(sky.height+12)-6
            NumberAnimation on pass {from:0;to:1;duration:Math.round(1000*sky.height/(20+flake.scaleFactor*29))+1800;loops:Animation.Infinite}
        }
    }
}
