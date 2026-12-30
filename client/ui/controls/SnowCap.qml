import QtQuick
import QtQuick.Controls.Basic

Canvas {
    id:cap
    property bool raised:false
    readonly property real seed:Math.random()
    readonly property real span:.4+.46*Math.random()
    readonly property real offset:Math.random()
    readonly property color frost:win.snowColor
    width:Math.max(1,parent.width*span)
    height:Math.max(3,Math.min(raised?12:8,parent.height*.18))
    x:(parent.width-width)*(.18+.64*offset)
    y:raised?-height*.1:-height*.40
    z:4;visible:win.winter;enabled:false
    opacity:win.dark?.69:.88
    onFrostChanged:requestPaint()
    onVisibleChanged:if(visible)requestPaint()
    onWidthChanged:requestPaint()
    onHeightChanged:requestPaint()
    onPaint:{
        const c=getContext("2d")
        c.reset()
        const bumps=Math.max(2,Math.min(11,Math.ceil(width/22)))
        const step=width/bumps
        c.beginPath();c.moveTo(0,height*.68)
        for(let i=0;i<bumps;i++){
            const v=Math.sin(i*9.72+seed*91)
            const x=(i+.48+.12*v)*step
            const y=height*(.18+.14*v)
            c.quadraticCurveTo(i*step+step*.18,y,x,y)
            c.quadraticCurveTo((i+.83)*step,y,(i+1)*step,height*(i===bumps-1?.68:.33+.12*v))
        }
        for(let i=bumps-1;i>=0;i--){
            const v=Math.cos(i*13.8+seed*53)
            c.quadraticCurveTo((i+.6)*step,height*(.76+.18*v),i*step,height*(.64+.05*v))
        }
        c.closePath();c.fillStyle=frost;c.fill()
    }
}
