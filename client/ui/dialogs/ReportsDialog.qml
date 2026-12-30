import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"

Popup {
    id: reports
    parent:Overlay.overlay;anchors.centerIn:parent;modal:true;focus:true;padding:22
    width:Math.min(win.width-60,740);height:Math.min(win.height-50,620)
    property bool server:false
    property var rows:[]
    property string status:""
    property string deleting:""
    readonly property var current:rows[selector.currentIndex]||null
    function show(remote){
        server=remote
        status=remote?"Запрос к API…":""
        deleting=""
        rows=remote?[]:hub.crashReports("")
        if(remote){controlApi.send({op:"reports"});timeout.restart()}
        open()
    }
    function removeReport(){
        if(!current)return
        if(deleting!==current.id){deleting=current.id;return}
        if(server){
            controlApi.send({op:"deleteReport",target:deleting})
            status="Обновление…";timeout.restart()
        }else rows=hub.crashReports(deleting)
        deleting=""
    }
    Timer {id:timeout;interval:12000;onTriggered:reports.status="Нет ответа. Для отчётов нужен API версии 2.10.2 или новее."}
    onClosed:{timeout.stop();rows=[];status="";deleting=""}
    Connections {
        target:controlApi
        function onDiagnostics(result){
            if(!reports.visible||!reports.server||!result.reports)return
            timeout.stop()
            reports.rows=result.reports
            reports.status=""
        }
        function onEnded(reason){if(reports.server)reports.close()}
    }
    background:Rectangle {color:win.surface;radius:18;border.color:win.line}
    contentItem:ColumnLayout {
        spacing:12
        LabelText {text:reports.server?"Сбои API":"Сбои клиента";font.pixelSize:22;font.bold:true}
        LabelText {Layout.fillWidth:true;wrapMode:Text.Wrap;color:win.dim
            text:"До 10 отчётов за 14 дней. Экспорт сохраняет выбранный отчёт в файл на этом компьютере."}
        Picker {id:selector;Layout.fillWidth:true;visible:count>0;model:reports.rows.map(r=>r.id)
            onCurrentIndexChanged:{reports.deleting="";if(body)body.contentY=0}}
        Rectangle {
            Layout.fillHeight:true;Layout.fillWidth:true;color:win.input;radius:10
            Flickable {
                id:body;anchors.fill:parent;anchors.margins:14;clip:true;contentHeight:details.implicitHeight
                ScrollBar.vertical:ScrollBar {}
                TextEdit {
                    id:details;width:parent.width-12;readOnly:true;selectByMouse:true;textFormat:TextEdit.PlainText
                    color:win.ink;font.family:"Consolas";font.pixelSize:14;wrapMode:TextEdit.WrapAnywhere
                    text:reports.current?.text||reports.status||"Нет отчётов"
                }
            }
        }
        LabelText {visible:!!reports.current&&!!reports.status;text:reports.status;color:win.dim;Layout.fillWidth:true}
        RowLayout {
            RemoteButton {text:"Экспорт";enabled:!!reports.current;onClicked:{
                reports.status=hub.exportReport(reports.current.text)?"Отчёт сохранён":"Файл не сохранён"
            }}
            RemoteButton {text:reports.deleting?"Подтвердить удаление":"Удалить";danger:true;enabled:!!reports.current;onClicked:reports.removeReport()}
            Item {Layout.fillWidth:true}
            RemoteButton {text:"Закрыть";onClicked:reports.close()}
        }
    }
}
