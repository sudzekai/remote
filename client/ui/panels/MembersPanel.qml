import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"

Rectangle {
    readonly property var visiblePeople:win.people.filter(p=>!p.creator)
    visible:!expanded;Layout.preferredWidth:Math.min(282,win.width*.238);Layout.fillHeight:true;color:surface;radius:16
    Snowfall {}
    ColumnLayout {
        anchors.fill:parent;anchors.margins:win.inset;spacing:win.gap
        RowLayout {
            Layout.preferredHeight:39;Layout.fillWidth:true;spacing:9
            LabelText {font.family:bootstrap.name;font.pixelSize:21;text:"\uf4cf";color:accent}
            LabelText {text:"Участники";font.bold:true;font.pixelSize:20;Layout.fillWidth:true}
            LabelText {text:String(visiblePeople.length+offlineNames.length);color:win.dim}
        }
        Rectangle {height:1;Layout.fillWidth:true;color:line}
        ListView {
            id:roster;Layout.fillWidth:true;Layout.fillHeight:true;clip:true;spacing:win.gap-3
            ScrollBar.vertical:ScrollBar {}
            model:[{section:"ОНЛАЙН",count:visiblePeople.length}].concat(visiblePeople,
                [{section:"НЕ В СЕТИ",count:offlineNames.length}],
                offlineNames)
            delegate:Item {
                width:roster.width;height:modelData.section?31:40
                property var member:modelData
                LabelText {
                    anchors.verticalCenter:parent.verticalCenter;visible:!!parent.member.section
                    text:(parent.member.section||"")+"   |   "+(parent.member.count||0)
                    color:win.dim;font.pixelSize:12;font.weight:Font.DemiBold
                }
                RowLayout {
                    anchors.fill:parent;visible:!parent.member.section;spacing:10
                    Rectangle {
                        width:36;height:36;radius:12;color:modelData.away?win.hover:tint
                        Photo {anchors.fill:parent;uid:modelData.id||"";nick:modelData.name||""}
                        Rectangle { width:13;height:13;radius:7;anchors.bottom:parent.bottom;anchors.right:parent.right;border.width:2;border.color:surface;color:modelData.away?win.dim:positive }
                    }
                    ColumnLayout {
                        Layout.fillWidth:true;spacing:0
                        RowLayout {
                            Layout.fillWidth:true;spacing:4
                            LabelText {text:modelData.name||"";Layout.maximumWidth:Math.max(55,roster.width-86-(modelData.creator?22:0)-(modelData.id===me?24:0));font.weight:Font.DemiBold;color:nickColor(modelData.id)}
                            CreatorMark {visible:!!modelData.creator}
                            LabelText {visible:modelData.id===me;text:"вы";color:win.dim;font.pixelSize:12}
                            Item {Layout.fillWidth:true}
                        }
                        LabelText {visible:!!modelData.admin||bans.includes(modelData.id);Layout.fillWidth:true;text:modelData.creator?"Создатель":bans.includes(modelData.id)?"Заблокирован":"Администратор";color:win.dim;font.pixelSize:12}
                    }
                    LabelText {visible:!!modelData.voice;font.family:bootstrap.name;text:"\uf48d";font.pixelSize:17;color:positive}
                }
                MemberClick {who:modelData}
            }
        }
    }
}
