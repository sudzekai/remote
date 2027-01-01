import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"
import "../panels"

Popup {
    id: adminPanel
    component AdminAction:RemoteButton {
        implicitWidth:184;implicitHeight:38
        leftPadding:8;rightPadding:8
        Layout.minimumWidth:184;Layout.maximumWidth:184
        Layout.minimumHeight:38;Layout.maximumHeight:38
    }

    width:win.width;height:win.height
    property int section:2
    readonly property string orderScope:"admin-"+encodeURIComponent(apiAddress.text.trim().toLowerCase()+"|"+apiTls.text.trim().toLowerCase())
    property var previewCache:({})
    function ordered(items){
        const ids=hub.roomPrefs(orderScope).order||[]
        const rank=id=>ids.includes(id)?ids.indexOf(id):ids.length
        return items.slice().sort((a,b)=>rank(a.id)-rank(b.id))
    }
    Popup {
        id:rootPanel;anchors.centerIn:Overlay.overlay;modal:true;width:Math.min(win.width-60,880);height:Math.min(win.height-50,650);padding:22
        background:Rectangle {color:surface;radius:16;border.color:line}
        contentItem:ColumnLayout {
            LabelText {text:"Аккаунты API  ·  "+adminPanel.accounts.length;font.pixelSize:21;font.bold:true}
            RowLayout {
                LabelText {text:"Регистрация"}
                Picker {id:rootMode;Layout.fillWidth:true;model:modeNames;onActivated:adminPanel.send("registration",{mode:modeKeys[currentIndex]})}
                AdminAction {visible:modeKeys[rootMode.currentIndex]==="invite";text:"Приглашение на сутки";onClicked:adminPanel.send("rootInvite")}
            }
            LabelText {text:adminPanel.message;Layout.fillWidth:true;color:accent}
            LabelText {text:"Выбранный сервер  ·  "+(adminPanel.room?.name||"—");color:win.dim}
            ListView {
                Layout.fillWidth:true;Layout.fillHeight:true;clip:true;spacing:8;model:adminPanel.accounts
                delegate:Rectangle {
                    width:ListView.view.width;height:108;radius:12;color:input
                    ColumnLayout {
                        anchors.fill:parent;anchors.margins:10
                        RowLayout {
                            LabelText {text:modelData.name+"  @"+modelData.id;font.bold:true;Layout.fillWidth:true}
                            AdminAction {text:modelData.banned?"Разблокировать":"Блокировать в API";danger:!modelData.banned;onClicked:adminPanel.send("globalBan",{target:modelData.id,value:!modelData.banned})}
                            AdminAction {
                                visible:!!adminPanel.room
                                readonly property bool member:modelData.rooms.includes(adminPanel.room?.name)
                                text:member?"Исключить":"Добавить на сервер"
                                onClicked:adminPanel.send(member?"removeMember":"addMember",{target:modelData.id})
                            }
                        }
                        LabelText {text:"Регистрация  "+memberDate(modelData.created,true)+"    Сообщений  "+modelData.messages+"    В голосовом  "+clockText(Math.floor(modelData.voiceMs/1000));color:win.dim}
                        LabelText {text:modelData.rooms.join("   ·   ")||"Нет серверов";Layout.fillWidth:true}
                    }
                }
            }
            AdminAction {text:"Готово";onClicked:rootPanel.close()}
        }
    }
    readonly property int page:room?section:0
    onSelectedIdChanged:{section=2;marked=[];logRows=[]}
    property var stats:({})
    property var logRows:[]
    property string apiRelease:""
    function metric(name,unit){
        const value=stats[name]
        return typeof value==="number"?value.toFixed(1)+" "+unit:"—"
    }
    function queryLogs(save){
        if(!linked||page!==6)return
        const query={op:save?"rotation":"logs",server:allRooms.checked?"":selectedId,
            feature:["","system","admin","user","error"][kindPicker.currentIndex]||"",text:logFilter.text}
        if(save)query.rotation={MB:Number(logMB.text),Days:Number(logDays.text),Files:Number(logCount.text)}
        controlApi.send(query)
    }
    onPageChanged:{
        message=""
        if(page===5)controlApi.send({op:"metrics"})
        if(page===6)queryLogs(false)
    }
    Timer {interval:2500;repeat:true;running:adminPanel.visible&&adminPanel.linked&&adminPanel.page===5
        onTriggered:controlApi.send({op:"metrics"})}
    property var marked:[]
    property var proposed:({})
    anchors.centerIn:Overlay.overlay;modal:true;padding:16;focus:true
    closePolicy:Popup.NoAutoClose
    property bool linked:false
    property bool waiting:false
    property var rooms:[]
    property var accounts:[]
    property string selectedId:""
    property string message:""
    property string action:""
    property string target:""
    readonly property var room:rooms.find(s=>s.id===selectedId)
    function openPanel(){
        apiAddress.text=address.text
        apiTls.text=tls.text;message="";open()
    }
    function send(op,extra={}){
        if(waiting)return
        message="";waiting=true
        controlApi.send(Object.assign({op:op,server:selectedId},extra))
    }
    function ask(op,uid=""){
        action=op;target=uid;confirmText.clear();confirmAdmin.open()
    }
    onClosed:{controlApi.logout();adminPassword.clear();confirmAdmin.close()}
    Connections {
        target:controlApi
        function onDiagnostics(result){
            if(result.release){
                adminPanel.stats=result.stats||{};adminPanel.apiRelease=result.release
            }else if(result.logs){
                adminPanel.logRows=result.logs
                logMB.text=String(result.rotation.MB);logDays.text=String(result.rotation.Days);logCount.text=String(result.rotation.Files)
                adminPanel.message=result.message
            }
        }
        function onEnded(reason){
            adminPanel.stats={};adminPanel.logRows=[];adminPanel.apiRelease="";logFilter.clear();allRooms.checked=false
            adminPanel.linked=false;adminPanel.waiting=false;adminPanel.message=reason
            rootPanel.close();adminPanel.previewCache={};adminPanel.accounts=[];adminPanel.rooms=[];adminPanel.selectedId="";confirmAdmin.close()
        }
        function onCatalog(result){
            const first=!adminPanel.linked
            adminPanel.linked=true;adminPanel.waiting=false;adminPanel.rooms=adminPanel.ordered(result.rooms);
            const icons=Object.assign({},adminPanel.previewCache)
            for(const r of result.rooms)if(r.preview!==undefined||r.icon!==undefined)icons[r.id]=r.preview||r.icon||""
            adminPanel.previewCache=icons;adminPanel.marked=[]
            adminPanel.accounts=result.accounts||[];rootMode.currentIndex=modeKeys.indexOf(result.registration||"closed");adminPanel.selectedId=result.id;adminPanel.message=result.text
            if(first&&result.rooms.length){
                adminPanel.selectedId=adminPanel.rooms[0].id;adminPanel.send("list");return
            }
            const s=adminPanel.room
            roomName.text=s?s.name:""
            const media=s?.video
            videoHeight.text=String(media?.Height||1440);videoFPS.text=String(media?.FPS||60);videoMbps.text=String(Math.min(20,media?.Mbps||20));idleMinutes.text=String(media?.Idle||0)
            const l=s?.storage?.limits
            maxMB.text=String(l?.MaxMB||100);quotaMB.text=String(l?.QuotaMB||2048)
            keepDays.text=String(l?.Days||7);keepDepth.text=String(l?.Depth||150)
            registrationPicker.currentIndex=s?modeKeys.indexOf(s.mode):2
        }
    }
    background:Rectangle {color:win.color}
    contentItem:RowLayout {
        spacing:14
        ServerRail {
            visible:adminPanel.linked;managing:true;enabled:!adminPanel.waiting
            entries:adminPanel.rooms;selectedRoom:adminPanel.selectedId;icons:adminPanel.previewCache
            onActivate:id=>{adminPanel.selectedId=id;adminPanel.send("list")}
            onCreateRequested:{
                adminPanel.selectedId="";roomName.clear();registrationPicker.currentIndex=2;adminPanel.message=""
            }
            onReordered:items=>{
                adminPanel.rooms=items
                hub.storeRooms(adminPanel.orderScope,adminPanel.selectedId,items.map(r=>r.id))
            }
        }
        Rectangle {
            Layout.preferredWidth:212;Layout.maximumWidth:212;Layout.fillHeight:true;color:surface;radius:16
            ColumnLayout {
                anchors.fill:parent;anchors.margins:14;spacing:8
                AdminAction {visible:adminPanel.linked;text:"Аккаунты API";onClicked:rootPanel.open()}
                Repeater {
                    model:adminPanel.linked&&adminPanel.room?["Участники","Хранилище","Голос и видео","Мониторинг","Журнал"]:[]
                    AdminAction {text:modelData;main:adminPanel.page===index+2;onClicked:adminPanel.section=index+2}
                }
                Item {Layout.fillHeight:true}
                AdminAction {visible:adminPanel.linked;text:"Отчёты о сбоях";onClicked:reportsDialog.show(true)}
                AdminAction {visible:adminPanel.linked;text:"Обновить список";onClicked:adminPanel.send("list")}
                AdminAction {text:connected?"Вернуться в чат":"Ко входу";onClicked:adminPanel.close()}
            }
        }
        Rectangle {
            Layout.fillWidth:true;Layout.fillHeight:true;color:surface;radius:18
        Snowfall {}
            ColumnLayout {
                anchors.fill:parent;anchors.margins:24;spacing:16
        Item {
            visible:!adminPanel.linked;Layout.fillWidth:true;Layout.fillHeight:true
            ColumnLayout {
                anchors.centerIn:parent;width:400;spacing:12;enabled:!adminPanel.waiting
                LabelText {text:"Remote Admin";font.pixelSize:20;font.bold:true}
                LabelText {text:"Подключение не прервёт текущий звонок.";color:win.dim}
                Field {id:apiAddress;placeholderText:"Домен или IP:порт API";onTextEdited:{apiTls.clear();adminPassword.clear()}}
                Field {id:apiTls;visible:/^[0-9.]+(:[0-9]+)?$/.test(apiAddress.text)||apiAddress.text.startsWith("[");placeholderText:"Имя TLS для IP"}
                Field {id:adminLogin;placeholderText:"Логин создателя";maximumLength:32}
                Field {id:adminPassword;placeholderText:"Пароль Remote Admin";echoMode:TextInput.Password;onAccepted:connectAdmin.clicked()}
                AdminAction {
                    id:connectAdmin;main:true;Layout.alignment:Qt.AlignHCenter;text:adminPanel.waiting?"Подключение…":"Подключиться"
                    onClicked:{
                        if(!adminLogin.text||!adminPassword.text){adminPanel.message="Введите логин и пароль";return}
                        adminPanel.waiting=true;adminPanel.message=""
                        controlApi.login(apiAddress.text,apiTls.text,adminLogin.text,adminPassword.text)
                        adminPassword.clear()
                    }
                }
            }
        }
        RowLayout {
            visible:adminPanel.linked;Layout.fillWidth:true;Layout.fillHeight:true;spacing:22;enabled:!adminPanel.waiting
            ColumnLayout {
                Layout.fillWidth:true;Layout.fillHeight:true;spacing:10
                LabelText {text:adminPanel.room?adminPanel.room.name:"Новый сервер";font.pixelSize:24;font.bold:true;Layout.fillWidth:true;elide:Text.ElideRight}
                ColumnLayout {
                    visible:adminPanel.page===0;Layout.fillWidth:true;spacing:12
                LabelText {text:"Параметры сервера";font.bold:true}
                Field {id:roomName;placeholderText:"Уникальное имя сервера";maximumLength:40}
                RowLayout {LabelText {text:"Вступление";color:win.dim} Picker {id:registrationPicker;model:modeNames;currentIndex:2;Layout.fillWidth:true}}
                RowLayout {
                    AdminAction {text:"Создать";main:true;enabled:!!roomName.text.trim()
                        onClicked:adminPanel.send("create",{name:roomName.text,mode:modeKeys[registrationPicker.currentIndex]})}
                }
                }
                RowLayout {
                    visible:adminPanel.page===2;Layout.fillWidth:true
                    LabelText {text:"Вступление";color:win.dim}
                    Picker {model:modeNames;currentIndex:modeKeys.indexOf(adminPanel.room?.mode||"closed");Layout.fillWidth:true
                        onActivated:adminPanel.send("configure",{name:adminPanel.room.name,mode:modeKeys[currentIndex]})}
                    AdminAction {text:"Удалить сервер";danger:true;onClicked:adminPanel.ask("remove")}
                }
                LabelText {visible:adminPanel.page===2;text:"Участники";font.bold:true}
                ListView {
                    visible:adminPanel.page===2;Layout.fillHeight:true;Layout.fillWidth:true;clip:true;spacing:6
                    model:adminPanel.room?.members||[]
                    ScrollBar.vertical:ScrollBar {}
                    delegate:RowLayout {
                        width:ListView.view.width-14
                        ColumnLayout {
                            Layout.fillWidth:true;spacing:2
                            LabelText {text:modelData.name;Layout.fillWidth:true;font.bold:true}
                            LabelText {text:"@"+modelData.id+(modelData.creator?" · Создатель":modelData.banned?" · Бан":modelData.admin?" · Администратор":"");font.pixelSize:12;Layout.fillWidth:true;color:win.dim}
                        }
                        AdminAction {visible:!modelData.creator&&!modelData.banned;text:modelData.admin?"Снять права":"Назначить админом"
                            onClicked:adminPanel.send("setAdmin",{target:modelData.id,value:!modelData.admin})}
                        AdminAction {text:"Пароль API";onClicked:adminPanel.ask("reset",modelData.id)}
                    }
                }
                RowLayout {
                    visible:!!adminPanel.room&&adminPanel.page===2
                    AdminAction {text:"Завершить показы";onClicked:adminPanel.send("stop")}
                    AdminAction {text:"Очистить чат";danger:true;onClicked:adminPanel.ask("clear")}
                }
                ColumnLayout {
                    visible:adminPanel.page===3;Layout.fillHeight:true;Layout.fillWidth:true;spacing:10
                    LabelText {text:"Вложения  ·  "+((adminPanel.room?.storage?.used||0)/1048576).toFixed(2)+" МБ";font.bold:true}
                    GridLayout {
                        columns:4;Layout.fillWidth:true
                        LabelText {text:"Файл, МБ"}
                        LabelText {text:"Квота, МБ"}
                        LabelText {text:"Срок, дней"}
                        LabelText {text:"Сообщения"}
                        Field {id:maxMB;validator:IntValidator {bottom:1;top:1024}}
                        Field {id:quotaMB;validator:IntValidator {bottom:1;top:1000000}}
                        Field {id:keepDays;validator:IntValidator {bottom:1;top:3650}}
                        Field {id:keepDepth;validator:IntValidator {bottom:1;top:500}}
                    }
                    RowLayout {
                        AdminAction {main:true;text:"Применить";enabled:maxMB.acceptableInput&&quotaMB.acceptableInput&&keepDays.acceptableInput&&keepDepth.acceptableInput&&Number(maxMB.text)<=Number(quotaMB.text)
                            onClicked:{
                                adminPanel.proposed={MaxMB:Number(maxMB.text),QuotaMB:Number(quotaMB.text),Days:Number(keepDays.text),Depth:Number(keepDepth.text)}
                                adminPanel.ask("storage")
                            }}
                        Picker {id:sortFiles;model:["По дате","По размеру","По автору"];Layout.fillWidth:true;currentIndex:0}
                        RemoteCheck {id:dupes;text:"Дубликаты";onToggled:adminPanel.marked=[];palette.windowText:ink}
                    }
                    ListView {
                        id:inventory;Layout.fillWidth:true;Layout.fillHeight:true;clip:true;spacing:5
                        model:rules.sortedFiles(adminPanel.room?.storage?.files||[],sortFiles.currentIndex,dupes.checked)
                        LabelText {anchors.centerIn:parent;visible:inventory.count===0;color:win.dim;text:"Список пуст"}
                        delegate:Rectangle {
                            width:inventory.width;height:56;radius:10;color:adminPanel.marked.includes(modelData.file)?tint:input
                            Column {
                                x:12;y:6;spacing:2;width:parent.width-24
                                LabelText {width:parent.width;text:modelData.filename+"   ·   "+(modelData.size/1048576).toFixed(2)+" МБ"}
                                LabelText {width:parent.width;text:"@"+modelData.id+"   ·   "+Qt.formatDateTime(new Date(modelData.time),"dd.MM.yyyy hh:mm")+(dupes.checked?"   ·   "+modelData.digest.slice(0,12):"");color:win.dim;font.pixelSize:12}
                            }
                            MouseArea {anchors.fill:parent;onClicked:{
                                const id=modelData.file, list=adminPanel.marked
                                adminPanel.marked=list.includes(id)?list.filter(x=>x!==id):list.concat([id])
                            }}
                        }
                    }
                    RowLayout {
                        AdminAction {text:"Выбрать все";onClicked:adminPanel.marked=inventory.model.map(x=>x.file)}
                        AdminAction {text:"Снять выбор";onClicked:adminPanel.marked=[]}
                        AdminAction {text:"Удалить ("+adminPanel.marked.length+")";danger:true;enabled:adminPanel.marked.length>0;onClicked:adminPanel.ask("eraseFiles")}
                    }
                }
                ColumnLayout {
                    visible:adminPanel.page===4;Layout.fillHeight:true;Layout.fillWidth:true;spacing:16
                    LabelText {text:"Ограничения для каждого видеопотока";font.bold:true}
                    GridLayout {
                        columns:2;Layout.fillWidth:true
                        LabelText {text:"Высота кадра, 360–1440 пикселей"}
                        Field {id:videoHeight;validator:IntValidator {bottom:360;top:1440}}
                        LabelText {text:"Частота, 5–60 FPS"}
                        Field {id:videoFPS;validator:IntValidator {bottom:5;top:60}}
                        LabelText {text:"Макс. битрейт, 1–20 Мбит/с"}
                        Field {id:videoMbps;validator:IntValidator {bottom:1;top:20}}
                        LabelText {text:"Отключение при бездействии, мин"}
                        Field {id:idleMinutes;validator:IntValidator {bottom:0;top:1440}}
                    }
                    LabelText {text:"0 отключает таймер. Учитываются голос, трансляции и сообщения.";wrapMode:Text.Wrap;color:win.dim;Layout.fillWidth:true}
                    AdminAction {text:"Сохранить";main:true;enabled:videoHeight.acceptableInput&&videoFPS.acceptableInput&&videoMbps.acceptableInput&&idleMinutes.acceptableInput
                        onClicked:adminPanel.send("videoLimits",{video:{Height:Number(videoHeight.text),FPS:Number(videoFPS.text),Mbps:Number(videoMbps.text),Idle:Number(idleMinutes.text)}})}
                    Item {Layout.fillHeight:true}
                }
                ColumnLayout {
                    visible:adminPanel.page===5;Layout.fillWidth:true;Layout.fillHeight:true;spacing:12
                    LabelText {text:"Весь сервер   ·   API "+adminPanel.apiRelease+"   ·   "+(adminPanel.stats.time?Qt.formatTime(new Date(adminPanel.stats.time),"hh:mm:ss"):"Сбор данных…");color:win.dim}
                    GridLayout {
                        Layout.fillWidth:true;columns:2;rowSpacing:10;columnSpacing:10
                        Repeater {
                            model:[
                                ["CPU сервера",adminPanel.metric("cpu","%")],
                                ["CPU API · 100% на ядро",adminPanel.metric("apiCPU","%")],
                                ["Память сервера",adminPanel.metric("used","МБ")+" / "+adminPanel.metric("mem","МБ")],
                                ["Память API · RSS",adminPanel.metric("rss","МБ")],
                                ["Диск · занято / доступно",adminPanel.metric("disk","ГБ")+" / "+adminPanel.metric("free","ГБ")],
                                ["Нагрузка за 1, 5 и 15 минут",adminPanel.stats.load||"—"],
                                ["Сеть · приём",adminPanel.metric("rx","КБ/с")],
                                ["Сеть · отправка",adminPanel.metric("tx","КБ/с")]]
                            delegate:Rectangle {
                                Layout.fillWidth:true;Layout.preferredWidth:240;implicitHeight:82;radius:14;color:input;border.color:line
                                ColumnLayout {
                                    anchors.fill:parent;anchors.margins:13;spacing:3
                                    LabelText {text:modelData[0];color:win.dim;Layout.fillWidth:true}
                                    LabelText {text:modelData[1];font.pixelSize:19;font.bold:true;Layout.fillWidth:true}
                                }
                            }
                        }
                    }
                    LabelText {text:"Температура";font.bold:true}
                    ListView {
                        Layout.fillHeight:true;Layout.fillWidth:true;clip:true;model:adminPanel.stats.sensors||[]
                        LabelText {visible:!parent.count;text:"Нет доступных датчиков";color:win.dim}
                        delegate:LabelText {width:ListView.view.width;height:26;text:(modelData.label||"Датчик")+"   ·   "+modelData.value.toFixed(1)+" °C";color:accent}
                    }
                }
                ColumnLayout {
                    visible:adminPanel.page===6;Layout.fillWidth:true;Layout.fillHeight:true;spacing:12
                    RowLayout {
                        Field {id:logFilter;maximumLength:64;placeholderText:"Логин, действие или результат";onAccepted:adminPanel.queryLogs(false)}
                        Picker {id:kindPicker;model:["Все типы","Система","Remote Admin","Участники","Ошибки"];currentIndex:0;Layout.preferredWidth:145;onActivated:adminPanel.queryLogs(false)}
                        RemoteCheck {id:allRooms;text:"Весь API";onClicked:adminPanel.queryLogs(false)}
                        AdminAction {text:"Найти";onClicked:adminPanel.queryLogs(false)}
                    }
                    LabelText {text:"Показано событий: "+adminPanel.logRows.length+"   ·   до 300 последних совпадений";color:win.dim}
                    ListView {
                        Layout.fillHeight:true;Layout.fillWidth:true;clip:true;spacing:5;model:adminPanel.logRows
                        LabelText {visible:!parent.count;anchors.centerIn:parent;text:"Нет событий по фильтру";color:win.dim}
                        delegate:Rectangle {
                            width:ListView.view.width;height:61;radius:11;color:input
                            Column {
                                x:12;y:8;width:parent.width-24;spacing:4
                                LabelText {width:parent.width;font.pixelSize:12;color:modelData.Kind==="error"?negative:win.dim
                                    text:Qt.formatDateTime(new Date(modelData.Time),"dd.MM.yyyy hh:mm:ss")+"   ·   "+modelData.Kind+"   ·   "+(adminPanel.rooms.find(s=>s.id===modelData.Room)?.name||modelData.Room||"API")}
                                LabelText {width:parent.width;text:(modelData.Actor?"@"+modelData.Actor+"    ":"")+modelData.Action+"   ·   "+modelData.Result}
                            }
                        }
                    }
                    LabelText {text:"Ротация журналов всего API";font.bold:true}
                    LabelText {text:"Каждые сутки или по размеру. При снижении лимитов старые архивы удаляются.";Layout.fillWidth:true;color:win.dim;wrapMode:Text.Wrap}
                    GridLayout {
                        Layout.fillWidth:true;columns:4
                        LabelText {text:"Файл, 1–64 МБ"}
                        LabelText {text:"Дней, 1–365"}
                        LabelText {text:"Архивов, 1–20"}
                        Item {width:1}
                        Field {id:logMB;validator:IntValidator {bottom:1;top:64}}
                        Field {id:logDays;validator:IntValidator {bottom:1;top:365}}
                        Field {id:logCount;validator:IntValidator {bottom:1;top:20}}
                        AdminAction {text:"Применить";main:true;enabled:logMB.acceptableInput&&logDays.acceptableInput&&logCount.acceptableInput;onClicked:adminPanel.queryLogs(true)}
                    }
                }
                Item {visible:adminPanel.page<2;Layout.fillHeight:true}
            }
        }
        LabelText {text:adminPanel.waiting?"Запрос к API…":adminPanel.message;Layout.fillWidth:true;color:accent;wrapMode:Text.Wrap}
            }
        }
    }
    Popup {
        id:confirmAdmin;anchors.centerIn:Overlay.overlay;width:440;modal:true;padding:22
        onClosed:confirmText.clear()
        background:Rectangle {radius:16;color:surface;border.color:line;Snowfall {}}
        contentItem:ColumnLayout {
            spacing:14
            LabelText {text:adminPanel.action==="reset"?"Новый пароль аккаунта API @"+adminPanel.target:
                adminPanel.action==="storage"?"Применить лимиты? Старые сообщения сверх глубины истории и просроченные вложения будут удалены сразу.":
                adminPanel.action==="eraseFiles"?"Удалить выбранные вложения ("+adminPanel.marked.length+")? Текст сообщений останется.":
                adminPanel.action==="clear"?"Удалить сообщения и вложения?":"Удалить сервер вместе с участниками, историей и файлами?";font.bold:true;Layout.fillWidth:true;wrapMode:Text.Wrap}
            LabelText {visible:adminPanel.action==="remove";text:"Для подтверждения введите «"+(adminPanel.room?.name||"")+"»";Layout.fillWidth:true;wrapMode:Text.Wrap;color:win.dim}
            Field {id:confirmText;visible:["reset","remove"].includes(adminPanel.action);echoMode:adminPanel.action==="reset"?TextInput.Password:TextInput.Normal}
            RowLayout {
                AdminAction {text:"Отмена";onClicked:confirmAdmin.close()}
                Item {Layout.fillWidth:true}
                AdminAction {text:"Подтвердить";danger:true;enabled:!confirmText.visible||(adminPanel.action==="remove"?confirmText.text===adminPanel.room?.name:confirmText.text.length>=8)
                    onClicked:{adminPanel.send(adminPanel.action,adminPanel.action==="storage"?{storage:adminPanel.proposed}:adminPanel.action==="eraseFiles"?{files:adminPanel.marked}:adminPanel.action==="reset"?{target:adminPanel.target,password:confirmText.text}:{name:confirmText.text});confirmAdmin.close()}}
            }
        }
    }
}
