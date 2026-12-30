import QtQuick
import QtQuick.Controls.Basic

Slider {
    id:control
    stepSize:1
    implicitHeight:28
    background:Rectangle {
        x:control.leftPadding;y:control.topPadding+(control.availableHeight-height)/2
        width:control.availableWidth;height:5;radius:3;color:line
        Rectangle {width:parent.width*control.visualPosition;height:parent.height;radius:3;color:accent}
    }
    handle:Rectangle {
        width:16;height:16;radius:8;color:surface;border.width:3;border.color:accent
        x:control.leftPadding+control.visualPosition*(control.availableWidth-width)
        y:control.topPadding+(control.availableHeight-height)/2
    }
}
