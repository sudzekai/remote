import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"

Rectangle {
    visible:!expanded;Layout.preferredWidth:238;Layout.fillHeight:true;color:surface;radius:16
    Snowfall {}
    ColumnLayout {
        anchors.fill:parent;anchors.margins:16;spacing:14
        ServerHeader {
            title:serverName;tint:win.profilePalette[win.roomColor-1]||win.brandColor;backgroundTint:win.profilePalette[win.bannerColor-1]||tint;logo:roomIcon;banner:roomBanner;Layout.fillWidth:true
            Layout.preferredHeight:Math.max(84,Math.min(112,win.height*0.135))
            Button {
                id:serverSwitch;anchors.fill:parent;hoverEnabled:true
                Accessible.name:"Профиль сервера"
                ToolTip.visible:hovered;ToolTip.delay:450;ToolTip.text:"Профиль сервера"
                background:Rectangle {radius:14;color:serverSwitch.hovered?"#16ffffff":"transparent";border.width:serverSwitch.visualFocus?2:0;border.color:accent}
                contentItem:Item {}
                HoverHandler {cursorShape:Qt.PointingHandCursor}
                onClicked:openProfile("")
                Keys.onReturnPressed:openProfile("")
            }
        }
        Button {
            Layout.fillWidth:true;implicitHeight:26;enabled:joined||!voiceLocked
            contentItem:LabelText {text:win.voiceTitle(win.activeId).toUpperCase()+"   |   "+win.roomVoicePeople.length;color:voiceSpace?accent:win.dim;font.pixelSize:12;font.bold:true
                LabelText {anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter;font.family:bootstrap.name;text:"\uf285";color:parent.color}
            }
            background:Rectangle {radius:9;color:parent.hovered?tint:"transparent";SnowCap {}}
            onClicked:openVoice()
        }
        Rectangle {
            visible:joined&&voiceId===activeId&&!!firstScreen;Layout.fillWidth:true;implicitHeight:Math.min(win.height*.14,112);radius:12;color:input
            Cover {anchors.fill:parent;anchors.margins:3;fillMode:Image.PreserveAspectFit;mediaSource:shots[firstScreen]?.image||""}
            LabelText {anchors.centerIn:parent;font.family:bootstrap.name;text:"\uf341";font.pixelSize:22;color:shots[firstScreen]?"white":ink}
            MouseArea {anchors.fill:parent;cursorShape:Qt.PointingHandCursor;onClicked:openVoice()}
        }
        ListView {
            Layout.fillHeight:true;Layout.fillWidth:true;model:win.roomVoicePeople;clip:true;spacing:12
            LabelText {visible:!win.roomVoicePeople.length;text:"Здесь пока никого нет";color:win.dim;font.pixelSize:13}
            delegate:ColumnLayout {
                id:person
                width:ListView.view.width;spacing:2
                readonly property var who:modelData
                RowLayout {
                    Layout.fillWidth:true;spacing:10
                    Photo {highlight:true;uid:person.who.id;nick:person.who.name;width:36;height:36;MemberClick {who:person.who}}
                    ColumnLayout {
                        Layout.fillWidth:true;spacing:1
                        RowLayout {
                            spacing:4;Layout.fillWidth:true
                            LabelText {text:person.who.name;font.weight:Font.DemiBold;Layout.fillWidth:true;Layout.minimumWidth:0;elide:Text.ElideRight;MemberClick {who:person.who}}
                            CreatorMark {visible:!!person.who.creator}
                            VoiceState {who:person.who}
                        }
                    }
                }
                RowLayout {
                    visible:person.who.voice&&person.who.id!==me;Layout.fillWidth:true
                    LabelText {visible:!!person.who.screen;text:"Голос";color:win.dim;font.pixelSize:12;Layout.preferredWidth:42}
                    Level {id:personal;enabled:!win.localMuted(person.who.id);objectName:"personalVolume";Layout.fillWidth:true;from:0;to:400;live:true;value:hub.volume(person.who.id);onMoved:hub.setVolume(person.who.id,Math.round(value));Accessible.name:"Громкость "+person.who.name}
                    LabelText {text:personal.enabled?Math.round(personal.value)+" %":"Мут";font.pixelSize:12;color:win.dim;Layout.preferredWidth:44}
                }
                RowLayout {
                    visible:!!person.who.screen&&person.who.id!==me;Layout.fillWidth:true
                    LabelText {text:"Экран";color:win.dim;font.pixelSize:12;Layout.preferredWidth:42}
                    ScreenLevel {id:screenAudio;member:person.who.id}
                    LabelText {text:Math.round(screenAudio.value)+" %";font.pixelSize:12;color:win.dim;Layout.preferredWidth:44}
                }
            }
        }
        RowLayout {
            visible:!!callStats.active;Layout.fillWidth:true
            LabelText {text:"Звонок";color:win.dim;font.pixelSize:13;Layout.fillWidth:true}
            LabelText {text:clockText(callDuration);color:positive;font.pixelSize:13}
        }
        Rectangle {
            Layout.fillWidth:true;id:voicePanel;implicitHeight:joined?184:62;color:input;radius:13;border.color:line
            ColumnLayout {
                anchors.fill:parent;anchors.margins:9;spacing:7
                Button {
                    visible:joined;Layout.fillWidth:true;implicitHeight:26
                    background:Rectangle {radius:8;color:parent.hovered?win.tint:"transparent"}
                    contentItem:LabelText {text:win.roomTitle(win.voiceId)+"  ·  "+win.voiceTitle(win.voiceId);color:win.positive;elide:Text.ElideRight;font.pixelSize:13;font.bold:true}
                    onClicked:win.showCall()
                    ToolTip.visible:hovered;ToolTip.text:"Вернуться к звонку"
                }
                RowLayout {
                    visible:win.joined;Layout.fillWidth:true;spacing:8
                    Rectangle {
                        id:pingBadge
                        readonly property color signalColor:ping<0?win.dim:ping<150?positive:negative
                        implicitHeight:32;implicitWidth:pingRow.implicitWidth+20;radius:11
                        color:Qt.alpha(signalColor,dark ? 0.13 : 0.09);border.color:Qt.alpha(signalColor,.23)
                        RowLayout {
                            id:pingRow;anchors.centerIn:parent;spacing:7
                            LabelText {font.family:bootstrap.name;text:"\uf61c";font.pixelSize:22;rotation:15;transformOrigin:Item.Center;color:pingBadge.signalColor}
                            LabelText {font.pixelSize:14;font.weight:Font.DemiBold;color:pingBadge.signalColor;text:ping<0?"— мс":ping>999?"999+ мс":ping+" мс"}
                        }
                    }
                    LabelText {
                        Layout.fillWidth:true;horizontalAlignment:Text.AlignHCenter
                        font.bold:true;font.pixelSize:12
                        text:win.callSecurity==="ready"?"E2EE":win.callSecurity==="denied"?"Ошибка":"Ключи…"
                        color:win.callSecurity==="ready"?positive:win.dim
                        HoverHandler {id:securityHint}
                        ToolTip.visible:securityHint.hovered
                        ToolTip.text:win.callSecurity==="ready"?"Сквозное шифрование включено":"Автоматический обмен ключами"
                    }
                    ToolIcon {voiceControl:true;
                        visible:joined;glyph:"\uf5bf";hint:"Выйти из голосового";danger:true
                        implicitWidth:30;implicitHeight:pingBadge.implicitHeight;size:16
                        onClicked:toggleJoin()
                    }
                }
                RowLayout {
                    Layout.fillWidth:true;spacing:6
                    RemoteButton {visible:!joined;enabled:!voiceLocked;Layout.fillWidth:true;leftPadding:4;rightPadding:4;main:true;text:voiceLocked?"Голос ограничен":"Подключиться";onClicked:toggleJoin()}
                    ToolIcon {voiceControl:true;
                        visible:joined;enabled:!screenLocked;objectName:"shareButton"
                        Layout.fillWidth:true;glyph:"\uf301";active:presenting
                        hint:presenting?"Остановить показ"+(metrics?"\n"+metrics:""):"Демонстрация экрана"
                        onClicked:toggleShare()
                    }
                    ToolIcon {voiceControl:true;
                        visible:joined;enabled:!cameraLocked;Layout.fillWidth:true;implicitWidth:32;active:cameraOn
                        glyph:"\uf21c";hint:cameraOn?"Остановить камеру":"Включить камеру"
                        onClicked:win.toggleCamera()
                    }
                    ToolIcon {
                        voiceControl:true;visible:joined;objectName:"noiseButton";Layout.fillWidth:true
                        enabled:!krisp;glyph:"\uf57c";active:rn&&!krisp;hint:"Шумоподавление RNNoise"
                        onClicked:{rn=!rn;hub.noise(rn);if(micOn)updateMic(true)}
                    }
                }
                RowLayout {
                    visible:joined;Layout.fillWidth:true;spacing:6
                    ToolIcon {voiceControl:true;
                        visible:joined;objectName:"micButton"
                        Layout.fillWidth:true;glyph:micOn?"\uf48d":"\uf48e";danger:!micOn
                        hint:deaf?"Сначала включите наушники":micOn?"Выключить микрофон":"Включить микрофон"
                        onClicked:toggleMic()
                    }
                    ToolIcon {voiceControl:true;
                        visible:joined;objectName:"headphonesButton"
                        Layout.fillWidth:true;glyph:"\uf413";danger:deaf;strike:deaf
                        hint:deaf?"Включить звук":"Выключить звук и микрофон"
                        onClicked:toggleDeaf()
                    }
                }
            }
        }
        Button {
            id:accountCard
            Layout.fillWidth:true;implicitHeight:60;padding:9;hoverEnabled:true
            readonly property string nickname:win.accountProfile.name||people.find(p=>p.id===me)?.name||me
            Accessible.name:"Настройки аккаунта · "+nickname
            background:Rectangle {radius:13;color:accountCard.hovered?tint:input;border.color:accountCard.activeFocus?accent:line;SnowCap {}}
            contentItem:RowLayout {
                spacing:10
                Photo {uid:me;nick:accountCard.nickname;Layout.preferredWidth:38;Layout.preferredHeight:38;MemberClick {who:win.profiles[win.me]||({})}}
                ColumnLayout {
                    spacing:1;Layout.fillWidth:true;Layout.minimumWidth:0
                    LabelText {text:accountCard.nickname;font.bold:true;Layout.fillWidth:true;Layout.minimumWidth:0;elide:Text.ElideRight}
                    LabelText {text:creator?"Создатель":admin?"Администратор":"Участник";color:win.dim;font.pixelSize:12}
                }
                SettingsButton {objectName:"settingsButton";implicitHeight:36;Layout.alignment:Qt.AlignRight|Qt.AlignVCenter}
            }
            onClicked:{soundDialog.tab="Аккаунт";soundDialog.open()}
        }
    }
}
