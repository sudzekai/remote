import QtQuick
import QtQuick.Controls.Basic

Button {
    id: a
    property string symbol:""
    property bool highContrast:false
    function luminance(c){
        const linear=x=>x<=.04045?x/12.92:Math.pow((x+.055)/1.055,2.4)
        return .2126*linear(c.r)+.7152*linear(c.g)+.0722*linear(c.b)
    }
    function readable(bg,fg){
        const x=luminance(bg),y=luminance(fg)
        if((Math.max(x,y)+.05)/(Math.min(x,y)+.05)>=4.5)return fg
        return x>.179?"black":"white"
    }
    property bool main: false
    property bool danger: false
    implicitHeight: 35+win.density*4; leftPadding: win.gap+2; rightPadding: win.gap+2
    opacity: enabled ? 1 : .5
    contentItem: LabelText {
        leftPadding:a.symbol?22:0
        LabelText {anchors.left:parent.left;anchors.verticalCenter:parent.verticalCenter
            font.family:bootstrap.name;text:a.symbol;color:parent.color;font.pixelSize:16}
        text: a.text; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
        font.weight: Font.DemiBold
        color: a.highContrast ? a.readable(a.background.color,win.ink) : a.main ? "white" : a.danger ? negative : ink
    }
    background: Rectangle {
        SnowCap {}
        radius: 10
        color: a.main ? (a.hovered ? Qt.lighter(win.brandColor,1.15) : win.brandColor) : a.hovered ? win.hover : win.tint
    }
    onPressed: forceActiveFocus()
}
