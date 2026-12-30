import QtQuick
import QtQuick.Effects
import QtQuick.Controls.Basic

Image {
    id:pic;asynchronous:true;autoTransform:true;clip:true
    fillMode:Image.PreserveAspectCrop;sourceSize.width:720
    layer.enabled:true
    layer.effect: MultiEffect {maskEnabled:true;maskSource:roundMask}
    Rectangle {id:roundMask;anchors.fill:parent;radius:12;layer.enabled:true;visible:false;color:ink}
}
