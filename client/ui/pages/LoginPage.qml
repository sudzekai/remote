import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"

Rectangle {
    property alias serverList: serverList
    property alias roomField: roomField
    property alias address: address
    property alias tls: tls
    property alias login: login
    property alias inviteInput: inviteInput
    property alias displayName: displayName
    property alias password: password
    property alias remember: remember
    anchors.fill: parent; visible: !connected
    color:win.color
        Snowfall {}
    RowLayout {
        anchors.centerIn: parent; width: Math.min(960,win.width-70); spacing: 76
        ColumnLayout {
            Layout.preferredWidth: 365;Layout.alignment: Qt.AlignTop;spacing: 12
            RowLayout {
                spacing:14
                Image { source:"qrc:/remote.png";Layout.preferredWidth:48;Layout.preferredHeight:48;mipmap:true }
                LabelText { text:"Remote";font.pixelSize:32;font.weight:Font.Bold }
            }
            SettingsButton {enabled:!busy}
            LabelText { text:"Мои серверы";font.pixelSize:24;font.weight:Font.DemiBold }
            ListView {
                id:serverList;Layout.fillWidth:true;Layout.preferredHeight:Math.min(count*82,325);clip:true;spacing:8;model:servers
                delegate: Rectangle {
                    width: ListView.view.width; height:74;radius:14;color:selected===index?tint:surface
                    border.color:selected===index?accent:line
                    ServerBadge {entry:modelData;anchors.left:parent.left;anchors.leftMargin:14;anchors.verticalCenter:parent.verticalCenter}
                    Column {
                        anchors.left:parent.left;anchors.leftMargin:68;anchors.right:parent.right;anchors.rightMargin:12;anchors.verticalCenter:parent.verticalCenter;spacing:4
                        LabelText { text:modelData.name;font.pixelSize:17;font.weight:Font.DemiBold;width:parent.width }
                        LabelText { text:modelData.addr;color:win.dim;width:parent.width }
                    }
                    MouseArea { anchors.fill:parent;enabled:!busy;onClicked:choose(index);cursorShape:Qt.PointingHandCursor }
                }
            }
            RemoteButton { symbol:"\uf64d";text:"Добавить сервер";enabled:!busy;onClicked:choose(-1) }
            RemoteButton {text:"Remote Admin";enabled:!busy;onClicked:adminPanel.openPanel()}
            LabelText { text:"Учётные записи хранятся на каждом\nсервере отдельно.";color:win.dim;lineHeight:1.35 }
        }
        Rectangle {
            Layout.preferredWidth: 470;Layout.fillWidth:true; implicitHeight:form.implicitHeight+56
            radius:22;color:surface;border.color:line
        Snowfall {}
            ColumnLayout {
                id:form;anchors.fill:parent;anchors.margins:28;spacing:registerMode?6:10;enabled:!busy
                RowLayout {
                    LabelText { text:selected<0?"Новый сервер":registerMode?"Регистрация":"Вход на сервер";font.pixelSize:25;font.weight:Font.DemiBold;Layout.fillWidth:true }
                    RemoteButton { text:"Удалить";danger:true;visible:selected>=0;onClicked:win.removeServer(selected) }
                }
                Field {id:roomField;placeholderText:"Имя сервера (пусто для основного)";maximumLength:40;onTextEdited:password.clear()}
                Field { id:address;placeholderText:"Домен или IP:порт";onTextEdited:password.clear() }
                Field { id:tls;visible:/^[0-9.]+(:[0-9]+)?$/.test(address.text)||address.text.startsWith("[");placeholderText:"Домен сертификата TLS для IP";onTextEdited:password.clear() }
                RowLayout {
                    RemoteButton { text:"Сохранить сервер";onClicked:enter(true) }
                    Item { Layout.fillWidth:true }
                    RemoteButton { text:registerMode?"К входу":"Регистрация";onClicked:{registerMode=!registerMode;error="";password.clear()} }
                }
                Item { implicitHeight:5 }
                Field { id:login;placeholderText:"Логин";maximumLength:32;onTextEdited:password.clear();onAccepted:enter() }
                Field {id:inviteInput;visible:registerMode;placeholderText:"Код приглашения (если нужен)";maximumLength:64}
                Field { id:displayName;visible:registerMode;placeholderText:"Отображаемое имя";maximumLength:32 }
                Field { id:password;echoMode:TextInput.Password;placeholderText:savedLogin?"Сессия сохранена":"Пароль · от 8 символов";onAccepted:enter() }
                RowLayout {
                    RemoteCheck {id:remember;checked:true;text:"Запомнить аккаунт";ToolTip.visible:hovered;ToolTip.text:"Автоматически входить при запуске Remote"}
                    Item {Layout.fillWidth:true}
                    RemoteButton {visible:!registerMode&&selected>=0&&!!servers[selected]?.user;text:"Забыть";onClicked:forgetAccount()}
                }
                LabelText { visible:!!error;text:error;color:error==="Сервер сохранён"?accent:negative;wrapMode:Text.Wrap;Layout.fillWidth:true;maximumLineCount:2 }
                RemoteButton { main:true;Layout.fillWidth:true;implicitHeight:48;text:busy?"Подключение…":registerMode?"Создать аккаунт":"Войти";onClicked:enter() }
            }
        }
    }
}
