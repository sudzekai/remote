import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"

Popup {
    id: camDialog
    onClosed:cameraList.model=[]
    modal:true;width:422;padding:20;anchors.centerIn:Overlay.overlay
    function chooseCamera(){cameraList.model=hub.cameras();cameraList.currentIndex=0;open()}
    background:Rectangle {radius:18;color:surface;border.color:line;Snowfall {}}
    contentItem:ColumnLayout {
        spacing:13
        LabelText {text:"Веб-камера";font.pixelSize:21;font.bold:true}
        Picker {id:cameraList;Layout.fillWidth:true;Layout.preferredWidth:320}
        LabelText {text:cameraList.count?"Видео увидят все участники голосового канала.":"Камера не найдена. Проверьте подключение и разрешения Windows.";Layout.fillWidth:true;wrapMode:Text.Wrap;color:win.dim}
        RowLayout {
            RemoteButton {text:"Отмена";onClicked:camDialog.close()}
            Item {Layout.fillWidth:true}
            RemoteButton {enabled:cameraList.currentIndex>=0&&cameraList.count>0;main:true;text:"Включить";onClicked:{
                notice="";cameraOn=hub.startCamera(cameraList.currentIndex);camDialog.close()
            }}
        }
    }
}
