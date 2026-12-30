import QtQuick
import QtQuick.Effects
import QtQuick.Controls.Basic

Image {
    property string mediaSource:""
    source:visible?hub.imageUrl(mediaSource):""
    cache:false
    id:pic;asynchronous:true;autoTransform:true;clip:true
    property string posterId:""
    property string localVideo:""
    property string stillImage:""
    function refresh(){stillImage=visible&&posterId&&localVideo?hub.posterFor(posterId,localVideo):""}
    Timer {id:refreshTimer;interval:0;onTriggered:pic.refresh()}
    onPosterIdChanged:refreshTimer.restart()
    onLocalVideoChanged:refreshTimer.restart()
    onVisibleChanged:refreshTimer.restart()
    Connections {
        target:hub
        function onPosterReady(id,uri){if(pic.visible&&id===pic.posterId)pic.stillImage=uri}
    }
    fillMode:Image.PreserveAspectCrop;sourceSize.width:720
    layer.enabled:pic.visible&&pic.status===Image.Ready
    layer.effect: MultiEffect {maskEnabled:true;maskSource:roundMask}
    Rectangle {id:roundMask;anchors.fill:parent;radius:12;layer.enabled:pic.visible&&pic.status===Image.Ready;visible:false;color:ink}
}
