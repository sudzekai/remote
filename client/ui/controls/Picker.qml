import QtQuick
import QtQuick.Controls.Basic

ComboBox {
    implicitHeight:39
    font.pixelSize:14
    contentItem:LabelText { text:parent.displayText;verticalAlignment:Text.AlignVCenter;leftPadding:7;rightPadding:20 }
    background:Rectangle {color:input;border.color:line;radius:8;SnowCap {}}
}
