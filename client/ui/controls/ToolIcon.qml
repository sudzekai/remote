import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

Button {
    id:tool
    required property string glyph
    required property string hint
    property int size:20
    property bool strike:false
    property bool danger:false
    property bool active:false
    property bool reinforced:false
    property bool voiceControl:false
    implicitHeight:39
    implicitWidth:voiceControl?(joined?34:44):implicitHeight
    Layout.minimumWidth:voiceControl?-1:implicitHeight
    Layout.maximumWidth:voiceControl?Number.POSITIVE_INFINITY:implicitHeight
    Layout.minimumHeight:implicitHeight;Layout.maximumHeight:implicitHeight
    padding:0;hoverEnabled:true;opacity:enabled?1:.4
    Accessible.name:hint
    ToolTip.visible:hovered
    ToolTip.delay:350
    ToolTip.text:hint
    HoverHandler {cursorShape:tool.enabled?Qt.PointingHandCursor:Qt.ArrowCursor}
    background:Rectangle {
        SnowCap {}
        radius:Math.min(12,width*.28)
        border.width:tool.visualFocus?2:0;border.color:win.accent
        color:tool.active?(tool.down?Qt.darker(win.brandColor,1.15):tool.hovered?Qt.lighter(win.brandColor,1.15):win.brandColor)
              :tool.danger?Qt.alpha(negative,tool.hovered ? 0.2 : 0.1)
              :tool.down?Qt.alpha(win.accent,.24):tool.hovered?Qt.alpha(win.accent,.14):tint
    }
    contentItem:Item {
        Text {
            anchors.centerIn:parent
            font.family:bootstrap.name;font.pixelSize:tool.size
            text:tool.glyph;color:tool.active?"white":tool.danger?negative:tool.hovered?win.accent:ink
            font.bold:tool.reinforced
            rotation:tool.reinforced?40:0
            scale:tool.down?0.92:1
            Behavior on scale {NumberAnimation {duration:85}}
        }
        Rectangle {anchors.centerIn:parent;visible:tool.strike;width:25;height:2;radius:1;rotation:45;color:negative}
    }
}
