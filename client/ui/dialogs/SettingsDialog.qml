import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"

Popup {
    id: soundDialog
    property alias device: device
    property alias outputPicker: outputPicker
    property alias master: master
    anchors.centerIn:Overlay.overlay;modal:true;width:770;height:Math.min(win.height-28,670);padding:20
    property string tab:"Звук"
    property bool serverMode:false
    readonly property var currentRoom:win.rooms.find(r=>r.id===win.activeId)||({})
    readonly property var serverTabs:win.admin?["Уведомления","Сервер","Модерация"]:["Уведомления"]
    property int previewColor:0
    property int previewBanner:0
    property string previewLogo:""
    property string previewCover:""
    property string iconData:""
    property bool logoDirty:false
    property bool coverDirty:false
    function serverSettings(){
        serverMode=true;tab=win.admin?"Сервер":"Уведомления";editRoom.text=serverName;editTextChannel.text=win.chatTitle(win.activeId);editVoiceChannel.text=win.voiceTitle(win.activeId)
        previewColor=win.roomColor;previewBanner=win.bannerColor
        previewLogo=roomIcon;previewCover=roomBanner;logoDirty=false;coverDirty=false
        open()
    }
    onTabChanged:{captureKey=-1;if(testing)stopTest()}
    property bool testing:false
    property bool restoreMic:false
    property string problem:""
    property real peak:0
    function startTest(){
        problem=""
        if(!testing){
            restoreMic=micOn
            if(micOn)updateMic(false)
        }
        testing=hub.testMic(micName,rn&&!krisp)
        if(!testing){
            problem="Не удалось открыть микрофон или наушники."
            stopTest()
        }
    }
    function stopTest(){
        hub.stopTest()
        testing=false
        peak=0
        if(restoreMic&&joined&&!deaf)updateMic(true)
        restoreMic=false
    }
    onAboutToHide:stopTest()
    onClosed:{if(serverMode){serverMode=false;tab="Звук";previewLogo="";previewCover="";iconData=""}captureKey=-1;oldPassword.clear();newPassword.clear()}
    onAboutToShow:{if(!connected&&["Аккаунт","Модерация"].includes(tab))tab="Звук";problem="";profileInfo="";if(connected&&accountUid)hub.send({op:"directory"});nickEdit.text=win.accountProfile.name||people.find(p=>p.id===me)?.name||me}
    Timer {
        running:soundDialog.testing;interval:40;repeat:true
        onTriggered:soundDialog.peak=Math.min(1,Math.max(0,1+20*Math.log10(Math.max(hub.testLevel(),0.00001))/70))
    }
    background:Rectangle {color:surface;radius:16;border.color:line;Snowfall {}}
    contentItem:Item {
        ColumnLayout {
            id:settingsNav;anchors.left:parent.left;anchors.top:parent.top;anchors.bottom:parent.bottom;width:176;spacing:5+win.density*2
            LabelText {text:"Настройки";font.bold:true;font.pixelSize:22;Layout.bottomMargin:12}
            Repeater {
                model:serverMode?soundDialog.serverTabs:connected?["Звук","Аккаунт","Горячие клавиши","Оверлей","Уведомления","Сигналы","Оформление","Загрузки"]:["Звук","Горячие клавиши","Оверлей","Уведомления","Сигналы","Оформление"]
                RemoteButton {text:modelData;Layout.fillWidth:true;main:soundDialog.tab===text;onClicked:soundDialog.tab=text}
            }
            Item {Layout.fillHeight:true}
            RemoteButton {text:"Отчёты о сбоях";Layout.fillWidth:true;onClicked:reportsDialog.show(false)}
            UpdateButton {Layout.fillWidth:true}
        }
        ColumnLayout {
            id:settingsBody;spacing:win.gap-2
            LabelText {
                text:soundDialog.tab+(soundDialog.tab==="Аккаунт"?"   ·   @"+me:"")
                Layout.fillWidth:true;elide:Text.ElideRight;font.pixelSize:22;font.bold:true
            }
            anchors.left:settingsNav.right;anchors.leftMargin:24;anchors.right:parent.right
            anchors.top:parent.top;anchors.bottom:parent.bottom
            ColumnLayout {
                Layout.fillWidth:true;Layout.minimumWidth:0;Layout.alignment:Qt.AlignLeft|Qt.AlignTop
            visible:soundDialog.tab==="Звук";spacing:9
            RowLayout {
                visible:!videoFull
                LabelText { text:"Микрофон";color:win.dim;Layout.preferredWidth:120 }
                Picker { id:device;Layout.fillWidth:true;Layout.preferredWidth:260;model:hub.devices(false);currentIndex:hub.deviceIndex(false);onActivated:{
                    if(!hub.chooseDevice(false,currentIndex))currentIndex=hub.deviceIndex(false)
                    refreshMic()
                }}
            }
            RowLayout {
                LabelText {text:"Громкость входа";Layout.preferredWidth:136}
                Level {id:gain;Layout.fillWidth:true;from:0;to:300;value:hub.sound("gain",100);onMoved:hub.levels(value,gate.value);Accessible.name:"Громкость микрофона"}
                LabelText {text:Math.round(gain.value)+" %";Layout.preferredWidth:64;horizontalAlignment:Text.AlignRight}
            }
            RowLayout {
                LabelText {text:"Порог активации";Layout.preferredWidth:136}
                Level {id:gate;Layout.fillWidth:true;from:-70;to:0;value:hub.sound("gate",-70);onMoved:hub.levels(gain.value,value);Accessible.name:"Порог активации"}
                LabelText {text:gate.value<=-70?"Выкл.":Math.round(gate.value)+" дБ";Layout.preferredWidth:64;horizontalAlignment:Text.AlignRight}
            }
            RowLayout {
                LabelText {text:"Шумоподавление";Layout.fillWidth:true}
                RemoteButton {
                    objectName:"noiseButton";enabled:!krisp;main:rn&&!krisp
                    text:krisp?"Krisp":rn?"RNNoise включён":"Выключено"
                    onClicked:{
                        if(soundDialog.testing&&!hub.testNoise(!rn)){
                            soundDialog.problem="Не удалось включить RNNoise."
                            return
                        }
                        rn=!rn
                        hub.noise(rn)
                        if(micOn)updateMic(true)
                    }
                }
            }
            Rectangle {
                Layout.fillWidth:true;implicitHeight:testBox.implicitHeight+28;radius:14;color:input
                ColumnLayout {
                    id:testBox;anchors.fill:parent;anchors.margins:14;spacing:10
                    RowLayout {
                        LabelText {text:"Проверка микрофона";font.weight:Font.DemiBold;Layout.fillWidth:true}
                        RemoteButton {
                            objectName:"testButton";enabled:!deaf
                            main:!soundDialog.testing;danger:soundDialog.testing
                            text:soundDialog.testing?"Остановить":"Послушать себя"
                            onClicked:soundDialog.testing?soundDialog.stopTest():soundDialog.startTest()
                        }
                    }
                    Rectangle {
                        Layout.fillWidth:true;implicitHeight:8;radius:4;color:tint
                        Rectangle {
                            height:parent.height;width:parent.width*soundDialog.peak
                            radius:4;color:soundDialog.peak>.94?negative:positive
                            Behavior on width {NumberAnimation {duration:40}}
                        }
                        Rectangle {visible:gate.value>-70;width:4;height:16;radius:2;y:-4;color:ink;x:(parent.width-width)*gate.position}
                    }
                    LabelText {
                        Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:13
                        color:soundDialog.problem?negative:win.dim
                        text:soundDialog.problem||(deaf?"Сначала включите наушники.":soundDialog.testing?
                            (soundDialog.restoreMic?"Вас слышно только в наушниках. После проверки микрофон снова включится в канале.":"Проверка идёт локально. Собеседники вас не слышат."):
                            "Наденьте наушники, чтобы избежать эха. Во время проверки ваш голос не передаётся в канал.")
                    }
                    LabelText {
                        visible:krisp;Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:13;color:win.dim
                        text:"Для сравнения с RNNoise выберите обычный микрофон вместо Krisp."
                    }
                }
            }
            RowLayout {
                visible:!videoFull
                LabelText {text:"Вывод звука";color:win.dim;Layout.preferredWidth:120}
                Picker {id:outputPicker;Layout.fillWidth:true;Layout.preferredWidth:260;model:hub.devices(true);currentIndex:hub.deviceIndex(true)
                    onActivated:{
                        if(!hub.chooseDevice(true,currentIndex)){currentIndex=hub.deviceIndex(true);soundDialog.problem="Не удалось переключить вывод звука."}
                        else soundDialog.problem=""
                    }
                }
            }
            RowLayout {
                LabelText { text:deaf?"Звук отключён":"Общий звук";color:deaf?negative:win.dim }
                Level { id:master;Layout.fillWidth:true;from:0;to:100;value:hub.sound("master",100);enabled:!deaf;onMoved:hub.master(value);Accessible.name:"Общий звук" }
                LabelText {text:deaf?"0 %":Math.round(master.value)+" %";Layout.preferredWidth:50}
            }
            }
            ColumnLayout {
                Layout.fillWidth:true;Layout.minimumWidth:0;Layout.alignment:Qt.AlignLeft|Qt.AlignTop
                visible:soundDialog.tab==="Аккаунт";spacing:9
                RowLayout {
                    Photo {uid:me;nick:nickEdit.text;width:76;height:76}
                    RemoteButton {text:"Выбрать фото";onClicked:profileInfo=hub.avatar()}
                    RemoteButton {visible:!!avatars[me];text:"Удалить";danger:true;onClicked:hub.send({op:"avatar",text:""})}
                }
                RowLayout {
                    RemoteButton {text:"Выбрать баннер";onClicked:{
                        const r=hub.selectImage(true,true)
                        if(r.data)hub.send({op:"userBanner",text:r.data})
                        else if(r.error)profileInfo=r.error
                    }}
                    RemoteButton {text:"Сбросить баннер";onClicked:hub.send({op:"userBanner",text:""})}
                    RemoteButton {text:"Профиль";onClicked:win.openProfile(win.me)}
                }
                RowLayout {
                    Layout.fillWidth:true
                    LabelText {Layout.fillWidth:true;text:"Регистрация   ·   "+memberDate(win.accountProfile.created||profiles[me]?.created);color:win.dim;font.pixelSize:13}
                    RemoteButton {text:"Сессии";onClicked:sessionsDialog.open()}
                }
                LabelText {text:"Цвет имени";font.bold:true}
                RowLayout {
                    spacing:8
                    Repeater {
                        model:profilePalette
                        delegate:Rectangle {
                            required property int index
                            required property string modelData
                            width:32;height:32;radius:16
                            color:modelData
                            readonly property bool chosen:(accountProfile.colorIndex||profiles[me]?.colorIndex)===index+1
                            border.width:chosen?3:paletteMouse.containsMouse?2:0
                            border.color:ink
                            LabelText {anchors.centerIn:parent;visible:parent.chosen;text:"\uf633";font.family:bootstrap.name;color:dark?"#231d30":"#ffffff"}
                            MouseArea {id:paletteMouse;anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor;onClicked:hub.send({op:"color",color:parent.index+1})}
                        }
                    }
                }
                LabelText {visible:!!win.accountUid;text:"Серверов  "+(accountProfile.servers||0)+"    Сообщений  "+(accountProfile.messages||0)+"    В голосовом  "+clockText(Math.floor((accountProfile.voiceMs||0)/1000));color:win.dim}
                LabelText {text:"Отображаемое имя";color:win.dim}
                RowLayout {
                    Field {id:nickEdit;maximumLength:32}
                    RemoteButton {text:"Сохранить";main:true;onClicked:hub.send({op:"nickname",name:nickEdit.text})}
                }
                LabelText {text:"Смена пароля";color:win.dim}
                Field {id:oldPassword;placeholderText:"Текущий пароль";echoMode:TextInput.Password}
                Field {id:newPassword;placeholderText:"Новый пароль · от 8 символов";echoMode:TextInput.Password}
                RowLayout { RemoteButton {text:"Изменить пароль";enabled:oldPassword.text.length>0&&newPassword.text.length>=8;onClicked:{
                    hub.passwordChange(me,oldPassword.text,newPassword.text);oldPassword.clear();newPassword.clear()
                }}
                    Item {Layout.fillWidth:true}
                    RemoteButton {text:"Выйти из аккаунта";danger:true;onClicked:{soundDialog.close();hub.logout()}}
                    RemoteButton {visible:!creator;danger:true;text:"Удалить аккаунт";onClicked:deleteDialog.ask("deleteSelf",me)}
                }
                LabelText {text:"После выхода черновики и скачанные файлы останутся на этом компьютере.";color:win.dim;Layout.fillWidth:true;wrapMode:Text.Wrap}
                LabelText {visible:!!profileInfo;text:profileInfo;color:accent;Layout.fillWidth:true;wrapMode:Text.Wrap}
            }
            ColumnLayout {
                Layout.fillWidth:true;Layout.minimumWidth:0;Layout.alignment:Qt.AlignLeft|Qt.AlignTop
                visible:soundDialog.tab==="Горячие клавиши";spacing:9
                Repeater {
                    model:["Микрофон","Наушники","Нажми и говори"]
                    RowLayout {
                        LabelText {text:modelData;Layout.fillWidth:true}
                        RemoteButton {
                            Layout.preferredWidth:218
                            text:captureKey===index?"Нажмите сочетание…":keyText(shortcuts[index])
                            main:captureKey===index
                            onClicked:{forceActiveFocus();captureKey=index;keyError=""}
                            onActiveFocusChanged:if(!activeFocus&&captureKey===index)captureKey=-1
                            Keys.priority:Keys.BeforeItem
                            Keys.onPressed:event=>{
                                if(captureKey!==index)return
                                event.accepted=true
                                if(event.key===Qt.Key_Escape){captureKey=-1;return}
                                let k=event.key
                                if(k>=Qt.Key_F1&&k<=Qt.Key_F12)k=112+k-Qt.Key_F1
                                else if(!(k===32||(k>=48&&k<=57)||(k>=65&&k<=90)))return
                                const mods=event.modifiers
                                k|=(mods&Qt.ControlModifier?256:0)|(mods&Qt.ShiftModifier?512:0)|(mods&Qt.AltModifier?1024:0)
                                if(shortcuts.some((s,i)=>i!==index&&((s&255)===(k&255)))){
                                    keyError="Основная клавиша уже используется";return
                                }
                                const a=shortcuts.slice();a[index]=k;shortcuts=a
                                hub.option("key"+index,k);captureKey=-1;keyError=""
                            }
                        }
                    }
                }
                LabelText {text:keyError||"Выберите кнопку и нажмите A–Z, цифру, пробел или F1–F12. Можно добавить Ctrl, Shift и Alt. Сочетания работают в голосовом канале и в фоне.";Layout.fillWidth:true;wrapMode:Text.Wrap;color:win.dim}
                RemoteCheck {text:"Нажми и говори";checked:ptt;onClicked:{ptt=checked;hub.option("ptt",ptt?1:0)}}
                LabelText {visible:ptt;text:"Включите микрофон и удерживайте выбранные клавиши во время речи.";Layout.fillWidth:true;wrapMode:Text.Wrap;color:win.dim}
            }
            ColumnLayout {
                Layout.fillWidth:true;Layout.minimumWidth:0;Layout.alignment:Qt.AlignLeft|Qt.AlignTop
                visible:soundDialog.tab==="Оверлей";spacing:9
                RemoteCheck {text:"Показывать участников поверх окон";checked:overlayEnabled;onClicked:{overlayEnabled=checked;hub.option("overlay",checked?1:0)}}
                LabelText {text:"Монитор";color:win.dim}
                Picker {
                    id:overlayMonitor;Layout.fillWidth:true
                    model:displayOptions.map(s=>s.name)
                    currentIndex:Math.max(0,displayOptions.findIndex(s=>s.key===chosenDisplay))
                    onActivated:{
                        chosenDisplay=displayOptions[currentIndex].key
                        hub.chooseDisplay(chosenDisplay);voiceOverlay.place()
                    }
                }
                LabelText {text:"Положение";color:win.dim}
                Picker {
                    Layout.fillWidth:true;model:["Левый край","Правый край","Верхний край","Нижний край"]
                    currentIndex:win.overlayEdge
                    onActivated:{win.overlayEdge=currentIndex;hub.option("overlayEdge",currentIndex)}
                }
                RowLayout {
                    Layout.fillWidth:true;spacing:12
                    LabelText {text:win.overlayEdge<2?"От верха":"От левого края"}
                    Level {
                        from:0;to:100;stepSize:1;value:win.edgeOffset;Layout.fillWidth:true
                        Accessible.name:"Положение вдоль края экрана"
                        onMoved:{win.edgeOffset=Math.round(value);hub.option("edgeOffset",win.edgeOffset)}
                    }
                    LabelText {text:win.edgeOffset+" %";Layout.preferredWidth:48;horizontalAlignment:Text.AlignRight}
                }
                RowLayout {
                    Layout.fillWidth:true;spacing:12
                    LabelText {text:"Прозрачность"}
                    Level {
                        from:0;to:90;stepSize:1;value:win.transparency;Layout.fillWidth:true
                        Accessible.name:"Прозрачность оверлея"
                        onMoved:{win.transparency=Math.round(value);hub.option("overlayTransparency",win.transparency)}
                    }
                    LabelText {text:win.transparency+" %";Layout.preferredWidth:48;horizontalAlignment:Text.AlignRight}
                }
                LabelText {text:"Аватар и имя говорящего остаются непрозрачными.";color:win.dim}
            }
            ColumnLayout {
                Layout.fillWidth:true;Layout.minimumWidth:0;Layout.alignment:Qt.AlignLeft|Qt.AlignTop
                visible:soundDialog.tab==="Сигналы";spacing:8
                RowLayout {
                    Layout.fillWidth:true
                    LabelText {text:"Громкость сигналов"}
                    Level {id:effectVolume;Layout.fillWidth:true;from:0;to:100;stepSize:1
                        value:hub.sound("effectVolume",70)
                        onMoved:hub.option("effectVolume",Math.round(value))}
                    LabelText {text:Math.round(effectVolume.value)+" %";Layout.preferredWidth:50}
                }
                Repeater {
                    model:["Вход в голосовой чат","Выход из голосового чата","Демонстрация экрана","Камера","Сообщение","Упоминание","Микрофон выключен","Микрофон включён","Наушники выключены","Наушники включены"]
                    RowLayout {
                        id:effectRow
                        required property int index
                        required property string modelData
                        Layout.fillWidth:true;spacing:9
                        LabelText {text:effectRow.modelData;Layout.fillWidth:true}
                        Picker {Layout.preferredWidth:168;model:["Обычный","Новогодний"]
                            currentIndex:hub.sound("winterCue"+effectRow.index,1)
                            onActivated:hub.option("winterCue"+effectRow.index,currentIndex)}
                        ToolIcon {glyph:"\uf4f4";hint:"Прослушать · "+effectRow.modelData
                            onClicked:hub.previewCue(effectRow.index)}
                    }
                }
            }
            ColumnLayout {
                Layout.fillWidth:true;Layout.minimumWidth:0;Layout.alignment:Qt.AlignLeft|Qt.AlignTop
                visible:serverMode&&soundDialog.tab==="Уведомления";spacing:14
                LabelText {text:win.serverName;Layout.fillWidth:true;font.bold:true;elide:Text.ElideRight}
        RowLayout {
            Layout.fillWidth:true
            LabelText {text:"Уведомления"}
            Picker {Layout.fillWidth:true;model:["Как в приложении","Выкл.","Упоминания","Все"];currentIndex:soundDialog.currentRoom.alerts||0
                onActivated:hub.send({op:"notifySettings",alerts:currentIndex,channelAlerts:soundDialog.currentRoom.channelAlerts||0})}
        }
        RowLayout {
            Layout.fillWidth:true
            LabelText {text:win.chatTitle(win.activeId);Layout.maximumWidth:148}
            Picker {Layout.fillWidth:true;model:["Как на сервере","Выкл.","Упоминания","Все"];currentIndex:soundDialog.currentRoom.channelAlerts||0
                onActivated:hub.send({op:"notifySettings",alerts:soundDialog.currentRoom.alerts||0,channelAlerts:currentIndex})}
        }
        RemoteButton {readonly property bool silent:(soundDialog.currentRoom.mutedUntil||0)>Date.now()
            text:silent?"Включить уведомления":"Без уведомлений на час";Layout.fillWidth:true;onClicked:{hub.send({op:"silence",seconds:silent?0:3600})}}
            }
            ColumnLayout {
                Layout.fillWidth:true;Layout.minimumWidth:0;Layout.alignment:Qt.AlignLeft|Qt.AlignTop
                visible:!serverMode&&soundDialog.tab==="Уведомления";spacing:9
                LabelText {text:"Всплывающие уведомления Remote";font.bold:true}
                Picker {Layout.fillWidth:true;model:["Отключены","Только упоминания","Все сообщения"];currentIndex:alerts;onActivated:{alerts=currentIndex;hub.notifications(currentIndex);toast.hide()}}
                LabelText {text:"Положение на экране";color:win.dim}
                Picker {Layout.fillWidth:true;enabled:alerts>0;model:["Слева вверху","Справа вверху","Слева внизу","Справа внизу"];currentIndex:toastCorner;onActivated:{toastCorner=currentIndex;hub.option("toastCorner",currentIndex)}}
                LabelText {text:"Звук сообщений";font.bold:true}
                Picker {Layout.fillWidth:true;model:["Отключён","Только упоминания","Все сообщения"];currentIndex:audioAlerts;onActivated:{audioAlerts=currentIndex;hub.option("audioAlerts",currentIndex)}}
                LabelText {text:"Введите @ в чате и выберите участника.";color:win.dim}
            }
            ColumnLayout {
                Layout.fillWidth:true;Layout.minimumWidth:0;Layout.alignment:Qt.AlignLeft|Qt.AlignTop
                visible:soundDialog.tab==="Оформление";spacing:9
                RowLayout {
                    Layout.fillWidth:true
                    LabelText {text:"Плотность интерфейса"}
                    Picker {Layout.fillWidth:true;model:["Компактный","Стандартный","Просторный"]
                        currentIndex:win.density
                        onActivated:{win.density=currentIndex;hub.option("uiDensity",currentIndex)}
                    }
                }
                RemoteCheck {text:"Новогоднее оформление";checked:win.winter
                    onClicked:{win.winter=checked;hub.option("winterDecor",checked?1:0)}}
                GridLayout {
                    columns:3;rowSpacing:14;columnSpacing:10;Layout.fillWidth:true
                    Repeater {
                        model:win.styles
                        delegate:Button {
                            id:styleCard
                            required property int index
                            required property var modelData
                            readonly property var swatch:modelData.colors
                            Layout.fillWidth:true;Layout.preferredWidth:154;implicitHeight:133;padding:5
                            Accessible.name:modelData.name
                            background:Rectangle {radius:12;color:styleCard.hovered?tint:input;border.width:2;border.color:styleCard.index===styleIndex?accent:line;SnowCap {}}
                            contentItem:ColumnLayout {
                                Rectangle {
                                    Layout.fillWidth:true;Layout.fillHeight:true;radius:8;color:styleCard.swatch.background
                                    RowLayout {
                                        anchors.fill:parent;anchors.margins:6;spacing:5
                                        Rectangle {
                                            Layout.fillHeight:true;implicitWidth:40;radius:5;color:styleCard.swatch.surface
                                            Rectangle {width:30;height:17;radius:4;x:5;y:5;color:styleCard.swatch.brand}
                                            Rectangle {width:30;height:5;radius:2;x:5;y:30;color:styleCard.swatch.dim}
                                        }
                                        Rectangle {
                                            Layout.fillHeight:true;Layout.fillWidth:true;radius:5;color:styleCard.swatch.surface
                                            Column {
                                                x:7;y:10;width:parent.width-14;spacing:7
                                                Rectangle {width:parent.width*.55;height:6;radius:3;color:styleCard.swatch.accent}
                                                Rectangle {width:parent.width;height:4;radius:2;color:styleCard.swatch.ink}
                                                Rectangle {width:parent.width*.7;height:4;radius:2;color:styleCard.swatch.dim}
                                                Rectangle {width:parent.width;height:17;radius:5;color:styleCard.swatch.tint}
                                            }
                                        }
                                    }
                                }
                                LabelText {Layout.fillWidth:true;Layout.minimumWidth:0;horizontalAlignment:Text.AlignHCenter;text:styleCard.modelData.name;color:styleCard.index===styleIndex?accent:ink}
                            }
                            onClicked:{applyStyle(index);styleMessage.text=""}
                        }
                    }
                }
                RowLayout {
                    RemoteButton {text:"Загрузить JSON";main:true;onClicked:{
                        const t=hub.loadTheme()
                        if(t.cancel)return
                        if(!t.name){styleMessage.text="Проверьте структуру JSON и значения цветов #RRGGBB.";return}
                        customStyle=t;applyStyle(4);styleMessage.text="Тема сохранена"
                    }}
                    RemoteButton {text:"Сохранить образец";onClicked:styleMessage.text=hub.exportTheme(chosenStyle)?"Файл темы сохранён":"Файл не сохранён"}
                }
                LabelText {id:styleMessage;Layout.fillWidth:true;color:win.dim;wrapMode:Text.Wrap}
            }
            ColumnLayout {
                Layout.fillWidth:true;Layout.minimumWidth:0;Layout.alignment:Qt.AlignLeft|Qt.AlignTop
                visible:soundDialog.tab==="Загрузки";spacing:12
                LabelText {text:"Вложения сохраняются в Загрузки / Remote Downloads"}
                RemoteButton {text:"Открыть папку";onClicked:hub.openDownloads()}
            }
            ColumnLayout {
                Layout.fillWidth:true;Layout.minimumWidth:0;Layout.alignment:Qt.AlignLeft|Qt.AlignTop
                visible:serverMode&&admin&&soundDialog.tab==="Модерация";spacing:9
                Layout.fillHeight:true
                LabelText {text:"Доступ · "+modeNames[modeKeys.indexOf(registration)];color:win.dim}
                RowLayout {
                    visible:admin
                    Picker {id:invitePeriod;Layout.fillWidth:true;model:["15 минут","1 час","24 часа","7 дней"];currentIndex:1}
                    SpinBox {id:uses;from:1;to:1000;value:1;editable:true}
                    RemoteButton {text:"Создать приглашение";main:true;onClicked:{moderationInfo="";hub.send({op:"invite",uses:uses.value,seconds:[900,3600,86400,604800][invitePeriod.currentIndex]})}}
                }
                RowLayout {
                    visible:!!issuedCode
                    Field {readOnly:true;text:issuedCode;font.pixelSize:13}
                    RemoteButton {text:"Отозвать";onClicked:hub.send({op:"revokeInvite",code:issuedCode})}
                    RemoteButton {text:"Копировать";onClicked:{hub.copyCode(issuedCode);moderationInfo="Скопировано"}}
                }
                LabelText {visible:admin;text:issuedCode?"Код до "+memberDate(codeUntil,true):"Выберите срок и количество использований.";color:win.dim}
                LabelText {visible:!!moderationInfo;text:moderationInfo;color:accent;Layout.fillWidth:true;wrapMode:Text.Wrap}
                LabelText {text:"Ограничения · "+Object.keys(limits).filter(id=>features.some(f=>restriction(id,f))).length;color:win.dim}
                ListView {
                    Layout.fillWidth:true;Layout.preferredHeight:Math.min(count*43,126);visible:count>0;clip:true;spacing:4
                    model:Object.keys(limits).filter(id=>features.some(f=>restriction(id,f)))
                    delegate:RowLayout {
                        width:ListView.view.width
                        LabelText {Layout.fillWidth:true;text:profiles[modelData]?.name||modelData}
                        RemoteButton {text:"Ограничения";enabled:modelData!==me&&(creator||!profiles[modelData]?.admin);onClicked:{limitDialog.uid=modelData;moderationInfo="";limitDialog.open()}}
                    }
                }
                LabelText { text:"Заблокированные   /   "+bans.length;color:win.dim }
            ListView {
                Layout.fillHeight:true;Layout.fillWidth:true;clip:true;spacing:8
                model:bans
                LabelText {visible:bans.length===0;text:"Блокировок нет";color:win.dim}
                delegate: RowLayout {
                    width:ListView.view.width
                    property var user:offlineNames.concat(people).find(p=>p.id===modelData)||({id:modelData})
                    LabelText {text:parent.user.name||modelData;Layout.fillWidth:true;MemberClick {who:parent.parent.user}}
                    RemoteButton {text:"Разблокировать";onClicked:hub.send({op:"unban",target:modelData})}
                }
            }
            }
            ColumnLayout {
                visible:serverMode&&admin&&soundDialog.tab==="Сервер"
                Layout.fillWidth:true;spacing:10
                ServerHeader {title:editRoom.text;logo:previewLogo;banner:previewCover;Layout.fillWidth:true;Layout.preferredHeight:112
                    tint:win.profilePalette[previewColor-1]||win.brandColor;backgroundTint:win.profilePalette[previewBanner-1]||tint}
                RowLayout {
                    Field {id:editTextChannel;maximumLength:40;placeholderText:"Название текстового канала";Layout.fillWidth:true}
                    Field {id:editVoiceChannel;maximumLength:40;placeholderText:"Название голосового канала";Layout.fillWidth:true}
                }
                Field {id:editRoom;maximumLength:40;placeholderText:"Название сервера";Layout.fillWidth:true}
                RowLayout {
                    RemoteButton {text:"Аватар";onClicked:{const r=hub.selectImage(false);if(r.data){iconData=r.data;previewLogo=iconData;logoDirty=true}}}
                    RemoteButton {text:"Удалить";onClicked:{iconData="";previewLogo="";logoDirty=true}}
                    RemoteButton {text:"Баннер";onClicked:{const r=hub.selectImage(true);if(r.data){previewCover=r.data;coverDirty=true}}}
                    RemoteButton {text:"Сбросить";onClicked:{previewCover="";coverDirty=true}}
                }
                Repeater {
                    model:["Основной цвет","Цвет баннера"]
                    ColumnLayout {
                        id:colorRow
                        required property int index
                        required property string modelData
                        LabelText {text:colorRow.modelData}
                        Row {
                            spacing:8
                            Repeater {
                                model:win.profilePalette
                                Rectangle {
                                    width:30;height:30;radius:15;color:modelData
                                    border.width:(colorRow.index?previewBanner:previewColor)===index+1?3:0;border.color:ink
                                    MouseArea {anchors.fill:parent;onClicked:{if(colorRow.index)previewBanner=index+1;else previewColor=index+1}}
                                }
                            }
                        }
                    }
                }
                RowLayout {
                    RemoteButton {text:"Стандартные цвета";onClicked:{previewColor=0;previewBanner=0}}
                    RemoteButton {text:"Сохранить";main:true;enabled:!!editRoom.text.trim();onClicked:{
                        hub.send({op:"style",name:editRoom.text.trim(),chatName:editTextChannel.text.trim(),voiceName:editVoiceChannel.text.trim(),color:previewColor,bannerColor:previewBanner})
                        if(logoDirty)hub.send({op:"brand",target:"icon",text:iconData})
                        if(coverDirty)hub.send({op:"brand",target:"banner",text:previewCover})
                    }}
                }
                LabelText {text:profileInfo;Layout.fillWidth:true}
            }
            Item {Layout.fillHeight:true;visible:soundDialog.tab!=="Модерация"}
            RemoteButton {text:"Готово";main:true;Layout.alignment:Qt.AlignRight;onClicked:soundDialog.close()}
        }
    }
}
