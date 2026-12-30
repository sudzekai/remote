import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

RowLayout {
    required property var who
    property bool overlayMode:false
    spacing:4
    LabelText {font.family:bootstrap.name;text:who.mute?"\uf48e":"\uf48d";font.pixelSize:12;color:who.mute?negative:positive}
    LabelText {font.family:bootstrap.name;text:"\uf413";font.pixelSize:12;color:who.deaf?negative:overlayMode?"white":win.dim}
    LabelText {visible:!!who.screen;font.family:bootstrap.name;text:"\uf301";font.pixelSize:13;color:positive}
    LabelText {visible:!!who.camera;font.family:bootstrap.name;text:"\uf21c";font.pixelSize:13;color:positive}
}
