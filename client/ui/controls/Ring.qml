import QtQuick
import QtQuick.Controls.Basic

Rectangle {
    id:ring;property var job:({})
    property string kind:"file"
    property string filename:""
    readonly property bool busy:["active","preparing","queued"].includes(job.state)
    readonly property real progress:job.done&&job.size?Math.min(1,job.done/job.size):0
    width:40;height:40;radius:kind==="file"||kind==="audio"?12:20;color:Qt.alpha(surface,.82)
    LabelText {anchors.centerIn:parent;font.family:bootstrap.name;font.pixelSize:19;color:ring.job.state==="error"?negative:ink
        text:ring.job.state==="error"?"\uf130":ring.kind==="video"?"\uf4f4":ring.kind==="audio"?"\uf49e":ring.kind==="image"?"\uf42a":/\.(zip|7z|rar|gz)$/i.test(ring.filename)?"\uf391":"\uf38b"}
    Canvas {id:arc;anchors.fill:parent;visible:ring.busy
        property color stroke:accent
        onStrokeChanged:requestPaint()
        onVisibleChanged:requestPaint()
        onPaint:{const c=getContext("2d");c.reset();c.lineWidth=3;c.strokeStyle=stroke;c.beginPath();c.arc(width/2,height/2,width/2-2,-Math.PI/2,ring.progress*2*Math.PI-Math.PI/2);c.stroke()}
    }
    onProgressChanged:arc.requestPaint()
}
