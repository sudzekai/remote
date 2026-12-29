import QtQuick
import QtMultimedia
import QtQuick.Controls.Basic
import QtQuick.Layouts

ApplicationWindow {
    id: win;objectName:"mainRoom"
    visible: true
    width: 1300; height: 810
    minimumWidth: 1050; minimumHeight: 680
    onVisibleChanged:if(!visible&&soundDialog&&soundDialog.testing)soundDialog.stopTest()
    property var customStyle:hub.customTheme()
    readonly property var styles:[{"name": "Тёмная", "dark": true, "colors": {"background": "#181818", "surface": "#1c1c1c", "input": "#181818", "hover": "#2e2e2e", "tint": "#2e2e2e", "positive": "#65dcb0", "negative": "#ff8e9d", "ink": "#e5ebf5", "dim": "#a4b4ce", "accent": "#b29aff", "line": "#2e2e2e", "brand": "#7452dd"}}, {"name": "Светлая", "dark": false, "colors": {"background": "#f1f4f8", "surface": "#ffffff", "input": "#fafbfd", "hover": "#edf1f7", "tint": "#eee9ff", "positive": "#08795a", "negative": "#c33549", "ink": "#19283e", "dim": "#63738a", "accent": "#7452dd", "line": "#dce3ed", "brand": "#7452dd"}}, {"name": "Север", "dark": true, "colors": {"background": "#0c1521", "surface": "#142132", "input": "#101b2a", "hover": "#233951", "tint": "#223852", "positive": "#5cd9bd", "negative": "#ff96ac", "ink": "#e8f2ff", "dim": "#9db4ce", "accent": "#84c7ff", "line": "#2c435d", "brand": "#2866be"}}, {"name": "Слива", "dark": true, "colors": {"background": "#191322", "surface": "#241c30", "input": "#1e1728", "hover": "#3a2a4b", "tint": "#402b49", "positive": "#89e4ba", "negative": "#ff8997", "ink": "#f8edf9", "dim": "#c4afce", "accent": "#efa6da", "line": "#443452", "brand": "#a44080"}}].concat(customStyle.name?[customStyle]:[])
    property int styleIndex:hub.themeIndex()
    readonly property var chosenStyle:styles[styleIndex]||styles[0]
    readonly property bool dark:chosenStyle.dark
    function applyStyle(i){styleIndex=i;hub.selectTheme(i,dark)}
    color:chosenStyle.colors.background
    readonly property color brandColor:chosenStyle.colors.brand
    readonly property color surface:chosenStyle.colors.surface
    readonly property color input:chosenStyle.colors.input
    readonly property color hover:chosenStyle.colors.hover
    readonly property color tint:chosenStyle.colors.tint
    readonly property color positive:chosenStyle.colors.positive
    readonly property color negative:chosenStyle.colors.negative
    readonly property color ink:chosenStyle.colors.ink
    readonly property color dim:chosenStyle.colors.dim
    readonly property color accent:chosenStyle.colors.accent
    readonly property color line:chosenStyle.colors.line
    palette.base:input;palette.window:surface;palette.button:surface;palette.buttonText:ink
    palette.text:ink;palette.windowText:ink;palette.highlight:win.brandColor;palette.highlightedText:"white"
    FontLoader { id:bootstrap;source:"qrc:/bootstrap-icons.ttf" }
    property bool deaf:false
    property bool micMuted:!!hub.sound("micMuted",0)
    function toggleJoin(){
        notice=""
        if(joined){setVideoFull(false);micOn=false;presenting=false}
        const mutedOutput=!joined&&!!hub.sound("headphonesMuted",0)
        joined=hub.join(!joined,mutedOutput)
        deaf=joined&&mutedOutput
        if(joined&&!deaf)updateMic(!micMuted)
    }
    function toggleMic(){
        if(!joined||deaf)return
        notice=""
        updateMic(!micOn)
        micMuted=!micOn
        hub.option("micMuted",micMuted?1:0)
    }
    function toggleDeaf(){
        if(!joined)return
        notice=""
        if(!deaf)micOn=false
        deaf=!deaf
        hub.deafen(deaf)
        hub.option("headphonesMuted",deaf?1:0)
        if(!deaf)updateMic(!micMuted)
    }
    function toggleShare(){
        if(presenting){hub.stopShare();return}
        shareDialog.screens=true;shareDialog.open();shareDialog.refresh()
    }
    component ToolIcon: Button {
        id:tool
        required property string glyph
        required property string hint
        property int size:20
        property bool strike:false
        property bool danger:false
        property bool active:false
        property bool reinforced:false
        property bool voiceControl:false
        implicitHeight:39
        implicitWidth:voiceControl?(joined?34:44):implicitHeight
        Layout.minimumWidth:voiceControl?-1:implicitHeight
        Layout.maximumWidth:voiceControl?Number.POSITIVE_INFINITY:implicitHeight
        Layout.minimumHeight:implicitHeight;Layout.maximumHeight:implicitHeight
        padding:0;hoverEnabled:true;opacity:enabled?1:.4
        Accessible.name:hint
        ToolTip.visible:hovered
        ToolTip.delay:350
        ToolTip.text:hint
        HoverHandler {cursorShape:tool.enabled?Qt.PointingHandCursor:Qt.ArrowCursor}
        background:Rectangle {
            radius:Math.min(12,width*.28)
            border.width:tool.visualFocus?2:0;border.color:win.accent
            color:tool.active?(tool.down?Qt.darker(win.brandColor,1.15):tool.hovered?Qt.lighter(win.brandColor,1.15):win.brandColor)
                  :tool.danger?Qt.alpha(negative,tool.hovered ? 0.2 : 0.1)
                  :tool.down?Qt.alpha(win.accent,.24):tool.hovered?Qt.alpha(win.accent,.14):tint
        }
        contentItem:Item {
            Text {
                anchors.centerIn:parent
                font.family:bootstrap.name;font.pixelSize:tool.size
                text:tool.glyph;color:tool.active?"white":tool.danger?negative:tool.hovered?win.accent:ink
                font.bold:tool.reinforced
                rotation:tool.reinforced?40:0
                scale:tool.down?0.92:1
                Behavior on scale {NumberAnimation {duration:85}}
            }
            Rectangle {anchors.centerIn:parent;visible:tool.strike;width:25;height:2;radius:1;rotation:45;color:negative}
        }
    }
    property bool joined:false
    property bool presenting:false
    onPresentingChanged:watchDelay.restart()
    onVisibilityChanged:if(watchDelay)watchDelay.restart()
    property var voiceTimes:[0,0]
    function clockText(seconds){
        return [Math.floor(seconds/3600),Math.floor(seconds/60)%60,seconds%60].map(n=>String(n).padStart(2,"0")).join(":")
    }
    Timer {interval:1000;running:joined;repeat:true;triggeredOnStart:true;onTriggered:voiceTimes=hub.voiceTime()}
    property bool cameraOn:false
    property var feeds:[]
    property string focusFeed:""
    property bool voiceSpace:false
    property string focused:""
    property var shots:({})
    property var showCamera:({})
    readonly property string firstScreen:feeds.find(k=>k[0]==="V")||""
    function openVoice(){
        if(!joined)toggleJoin()
        if(joined){voiceSpace=true;composer.focus=false}
    }
    function backToChat(){setVideoFull(false);focused="";expanded=false;voiceSpace=false}
    property int ping:-1
    property var previewQueue:[]
    function still(k){
        hub.requestFrame(k)
        if(k!=="V"+me&&!previewQueue.includes(k))previewQueue=previewQueue.concat([k])
        watchDelay.restart()
    }
    Timer {
        id:watchDelay;interval:85
        onTriggered:{
            if(!joined){hub.keepAwake(false);previewQueue=[];return}
            const live=[]
            if(voiceSpace&&!adminPanel.visible&&win.visible){
                for(const p of voicePeople){
                    if(p.id===me||(videoFull&&p.id!==focused))continue
                    if(p.screen&&(!p.camera||!showCamera[p.id])){
                        if(p.id===focused)live.push("V"+p.id)
                    }else if(p.camera)live.push("C"+p.id)
                }
            }
            hub.keepAwake(presenting||(win.visibility!==Window.Minimized&&live.some(k=>k[0]==="V")))
            hub.send({op:"watch",live:live,stills:previewQueue})
            previewQueue=[]
        }
    }
    onVoiceSpaceChanged:{
        if(voiceSpace)for(const k of feeds)if(k[0]==="V")still(k)
        watchDelay.restart()
    }
    onShowCameraChanged:watchDelay.restart()
    onFocusedChanged:watchDelay.restart()
    onVideoFullChanged:watchDelay.restart()
    Connections {target:win;function onVisibleChanged(){watchDelay.restart()}}
    Connections {target:adminPanel;function onVisibleChanged(){watchDelay.restart()}}
    function syncFeeds(){
        const keys=[]
        if(joined){
            for(const p of people)if(p.screen)keys.push("V"+p.id)
            for(const p of people)if(p.camera)keys.push("C"+p.id)
        }
        if(!keys.includes(focusFeed)){setVideoFull(false);focusFeed=""}
        if(!people.some(p=>p.voice&&p.id===focused))focused=""
        if(keys.join("|")!==feeds.join("|")){
            let remaining={}
            for(const k of keys)if(k[0]==="V"){
                if(shots[k])remaining[k]=shots[k]
                else if(voiceSpace||k===keys[0])still(k)
            }
            shots=remaining;feeds=keys;showCamera={};watchDelay.restart()
        }
    }
    onJoinedChanged:{if(!joined){backToChat();voiceTimes=hub.voiceTime()}syncFeeds()}
    onPeopleChanged:syncFeeds()
    function enlarge(key){
        if(videoFull){setVideoFull(false);return}
        focusFeed=key;setVideoFull(true)
    }
    Popup {
        id:camDialog;modal:true;width:422;padding:20;anchors.centerIn:Overlay.overlay
        background:Rectangle {radius:18;color:surface;border.color:line}
        contentItem:ColumnLayout {
            spacing:13
            LabelText {text:"Веб-камера";font.pixelSize:21;font.bold:true}
            Picker {id:cameraList;Layout.fillWidth:true;Layout.preferredWidth:320}
            LabelText {text:cameraList.count?"Видео увидят все участники голосового канала.":"Камера не найдена. Проверьте подключение и разрешения Windows.";Layout.fillWidth:true;wrapMode:Text.Wrap;color:dim}
            RowLayout {
                Action {text:"Отмена";onClicked:camDialog.close()}
                Item {Layout.fillWidth:true}
                Action {enabled:cameraList.currentIndex>=0&&cameraList.count>0;main:true;text:"Включить";onClicked:{
                    notice="";cameraOn=hub.startCamera(cameraList.currentIndex);camDialog.close()
                }}
            }
        }
    }
    property bool micOn:false
    property bool ptt:!!hub.sound("ptt",0)
    property bool talking:false
    property bool overlayEnabled:!!hub.sound("overlay",0)
    readonly property int oldCorner:hub.sound("corner",0)
    property var displayOptions:hub.displays()
    property string chosenDisplay:hub.overlayDisplay()
    property int overlayEdge:Math.max(0,Math.min(3,hub.sound("overlayEdge",oldCorner%2)))
    property int edgeOffset:Math.max(0,Math.min(100,hub.sound("edgeOffset",oldCorner<2?0:100)))
    property int transparency:Math.max(0,Math.min(90,hub.sound("overlayTransparency",50)))
    property var speakers:[]
    property var shortcuts:[hub.sound("key0",845),hub.sound("key1",836),hub.sound("key2",86)]
    property int captureKey:-1
    property string keyError:""
    function keyText(n){
        const vk=n&255
        return (n&256?"Ctrl + ":"")+(n&512?"Shift + ":"")+(n&1024?"Alt + ":"")+(vk>=112?"F"+(vk-111):vk===32?"Пробел":String.fromCharCode(vk))
    }
    Timer {interval:75;running:joined;repeat:true;onTriggered:win.speakers=hub.speakers()}
    Window {
        id:voiceOverlay;transientParent:null;title:"Remote · Оверлей"
        flags:Qt.Tool|Qt.FramelessWindowHint|Qt.WindowStaysOnTopHint|Qt.WindowTransparentForInput|Qt.WindowDoesNotAcceptFocus
        color:"transparent";visible:overlayEnabled&&joined&&voicePeople.length>0
        width:262;height:Math.min(Screen.height-36,voicePeople.length*49+12)
        function place(){if(visible)hub.keepOverlay(voiceOverlay,win.overlayEdge,win.edgeOffset,true)}
        onVisibleChanged:if(visible)Qt.callLater(place)
        onHeightChanged:if(visible)Qt.callLater(place)
        Connections {
            target:win
            function onOverlayEdgeChanged(){voiceOverlay.place()}
            function onEdgeOffsetChanged(){voiceOverlay.place()}
        }
        Timer {interval:250;repeat:true;running:voiceOverlay.visible;onTriggered:voiceOverlay.place()}
        Column {
            anchors.fill:parent;anchors.margins:6;spacing:5
            Repeater {
                model:voiceOverlay.visible?voicePeople:[]
                Item {
                    required property var modelData
                    id:overlayRow
                    width:250;height:44
                    opacity:win.speakers.includes(modelData.id)?1:1-win.transparency/100
                    layer.enabled:opacity<1
                    Behavior on opacity {NumberAnimation {duration:100}}
                    Row {
                        anchors.left:parent.left;anchors.verticalCenter:parent.verticalCenter;spacing:7
                        Photo {uid:overlayRow.modelData.id;nick:overlayRow.modelData.name;width:32;height:32}
                        LabelText {
                            anchors.verticalCenter:parent.verticalCenter
                            text:overlayRow.modelData.name;width:Math.min(implicitWidth,overlayRow.width-46-overlayIcons.width)
                            color:"white";style:Text.Outline;styleColor:"#b0000000";font.weight:Font.DemiBold
                        }
                        VoiceState {id:overlayIcons;anchors.verticalCenter:parent.verticalCenter;who:overlayRow.modelData;overlayMode:true}
                    }
                }
            }
        }
    }

    property bool rn:hub.sound("noise",1)!==0
    property int inputRevision:0
    readonly property string micName:{const revision=inputRevision;return hub.inputId(device.currentIndex)}
    readonly property bool krisp:{const revision=inputRevision;return hub.isKrisp(device.currentIndex)}
    function refreshMic(){
        ++inputRevision
        if(soundDialog.testing)soundDialog.startTest()
        else if(joined&&!deaf&&!micMuted)updateMic(true)
    }
    property string metrics:""
    property string notice:""
    property string transferStatus:""
    onNoticeChanged:{if(notice)hideNotice.restart();else hideNotice.stop()}
    Timer {id:hideNotice;interval:4800;onTriggered:notice=""}
    function updateMic(on){micOn=hub.mic(on,micName,rn&&!krisp)}
    component Picker:ComboBox {
        implicitHeight:39
        font.pixelSize:14
        contentItem:LabelText { text:parent.displayText;verticalAlignment:Text.AlignVCenter;leftPadding:7;rightPadding:20 }
        background:Rectangle {color:input;border.color:line;radius:8}
    }
    component RemoteCheck:CheckBox {
        id:box;spacing:9;padding:4;hoverEnabled:true
        indicator:Rectangle {
            x:box.leftPadding;y:(box.height-height)/2;implicitWidth:21;implicitHeight:21;radius:7
            color:box.checked?brandColor:input;border.width:2
            border.color:box.visualFocus||box.hovered?accent:box.checked?brandColor:line
            LabelText {anchors.centerIn:parent;visible:box.checked;text:"✓";font.bold:true;color:"white"}
        }
        contentItem:LabelText {
            text:box.text;leftPadding:box.indicator.width+box.spacing
            verticalAlignment:Text.AlignVCenter;color:ink
        }
    }
    component ScreenLevel: Level {
        id:screenSlider
        required property string member
        Layout.fillWidth:true;from:0;to:400;live:true
        value:hub.screenVolume(member)
        onMoved:hub.screenGain(member,Math.round(value))
        Accessible.name:"Громкость демонстрации"
        Connections {
            target:hub
            function onScreenLevelChanged(id,level){
                if(id===screenSlider.member&&!screenSlider.pressed)screenSlider.value=level
            }
        }
    }
    component Level: Slider {
        id:control
        stepSize:1
        implicitHeight:28
        background:Rectangle {
            x:control.leftPadding;y:control.topPadding+(control.availableHeight-height)/2
            width:control.availableWidth;height:5;radius:3;color:line
            Rectangle {width:parent.width*control.visualPosition;height:parent.height;radius:3;color:accent}
        }
        handle:Rectangle {
            width:16;height:16;radius:8;color:surface;border.width:3;border.color:accent
            x:control.leftPadding+control.visualPosition*(control.availableWidth-width)
            y:control.topPadding+(control.availableHeight-height)/2
        }
    }
    Popup {
        id:shareDialog
        anchors.centerIn:Overlay.overlay;modal:true;width:Math.min(win.width-60,758);height:Math.min(win.height-50,626);padding:22
        property var items:[]
        property bool screens:true
        property int selectedSource:-1
        property var pictures:({})
        readonly property var choices:items.filter(i=>i.screen===screens)
        function refresh(){
            items=hub.sources();pictures={};selectedSource=choices.length?choices[0].index:-1
            sourceGrid.positionViewAtBeginning()
        }
        function changeTab(isScreen){
            if(isScreen===screens)return
            screens=isScreen;selectedSource=choices.length?choices[0].index:-1
            sourceGrid.positionViewAtBeginning()
        }
        onClosed:{hub.cancelPreviews();items=[];pictures={};selectedSource=-1}
        Connections {
            target:hub
            function onSourcePreview(index,image){
                if(!shareDialog.visible)return
                const next=Object.assign({},shareDialog.pictures)
                next[index]=image
                shareDialog.pictures=next
            }
        }
        background:Rectangle{color:surface;radius:18;border.color:line}
        contentItem:ColumnLayout {
            spacing:13
            RowLayout {
                Layout.fillWidth:true
                LabelText {text:"Демонстрация экрана";font.pixelSize:22;font.bold:true;Layout.fillWidth:true}
                ToolIcon {glyph:"\uf659";hint:"Закрыть";implicitHeight:31;size:16;onClicked:shareDialog.close()}
            }
            RowLayout {
                Layout.fillWidth:true;spacing:8
                Action {text:"Экраны";main:shareDialog.screens;Layout.preferredWidth:116;onClicked:shareDialog.changeTab(true)}
                Action {text:"Окна";main:!shareDialog.screens;Layout.preferredWidth:116;onClicked:shareDialog.changeTab(false)}
                Item {Layout.fillWidth:true}
                ToolIcon {glyph:"\uf130";hint:"Обновить список";implicitHeight:36;size:16;onClicked:shareDialog.refresh()}
            }
            GridView {
                id:sourceGrid;Layout.fillWidth:true;Layout.fillHeight:true;clip:true
                model:shareDialog.choices;cellWidth:Math.floor((width-8)/3);cellHeight:161
                boundsBehavior:Flickable.StopAtBounds
                ScrollBar.vertical:ScrollBar {}
                LabelText {anchors.centerIn:parent;visible:!sourceGrid.count;text:"Нет доступных источников";color:dim}
                delegate:Rectangle {
                    id:card;required property var modelData
                    readonly property bool chosen:shareDialog.selectedSource===modelData.index
                    width:sourceGrid.cellWidth-8;height:sourceGrid.cellHeight-9;radius:13
                    color:chosen?Qt.alpha(accent,.13):hover.containsMouse?tint:input
                    border.color:chosen?accent:hover.containsMouse?dim:line;border.width:chosen?2:1
                    Component.onCompleted:if(shareDialog.pictures[modelData.index]===undefined)hub.previewSource(modelData.index)
                    Rectangle {
                        anchors{top:parent.top;left:parent.left;right:parent.right;margins:7}
                        height:108;radius:8;color:"#131316"
                        Image {id:shot;anchors.fill:parent;anchors.margins:2;fillMode:Image.PreserveAspectFit;cache:false;source:shareDialog.pictures[card.modelData.index]||""}
                        LabelText {anchors.centerIn:parent;visible:shot.status!==Image.Ready;font.family:bootstrap.name;text:"\uf301";color:"#929198";font.pixelSize:24}
                        Rectangle {anchors.right:parent.right;anchors.top:parent.top;anchors.margins:6;visible:card.chosen;width:23;height:23;radius:12;color:accent
                            LabelText {anchors.centerIn:parent;font.family:bootstrap.name;text:"\uf26e";color:"white";font.pixelSize:17}}
                    }
                    LabelText {anchors{left:parent.left;right:parent.right;bottom:parent.bottom;margins:10}
                        text:card.modelData.title;font.pixelSize:13;font.weight:Font.DemiBold}
                    MouseArea {id:hover;anchors.fill:parent;cursorShape:Qt.PointingHandCursor;hoverEnabled:true
                        onClicked:shareDialog.selectedSource=card.modelData.index
                        ToolTip.visible:containsMouse;ToolTip.delay:600;ToolTip.text:card.modelData.title}
                }
            }
            Rectangle {Layout.fillWidth:true;implicitHeight:1;color:line}
            RowLayout {
                Layout.fillWidth:true;spacing:12
                ColumnLayout {
                    Layout.fillWidth:true;spacing:5
                    LabelText {text:"Разрешение";color:dim;font.pixelSize:13}
                    Picker {id:quality;model:["1080p","1440p","720p","540p"];Layout.fillWidth:true}
                }
                ColumnLayout {
                    Layout.fillWidth:true;spacing:5
                    LabelText {text:"Частота кадров";color:dim;font.pixelSize:13}
                    Picker {id:frames;model:["60 FPS","30 FPS","24 FPS","15 FPS"];Layout.fillWidth:true}
                }
            }
            RowLayout {
                Layout.fillWidth:true
                RemoteCheck {id:systemAudio;text:"Передавать звук"}
                Item {Layout.fillWidth:true}
                Action {text:"Отмена";onClicked:shareDialog.close()}
                Action {text:"Начать показ";main:true;enabled:shareDialog.selectedSource>=0;onClicked:{
                    notice="";metrics=""
                    presenting=hub.share(shareDialog.selectedSource,parseInt(quality.currentText),parseInt(frames.currentText),systemAudio.checked)
                    shareDialog.close()
                }}
            }
        }
    }
    title: "Remote  /  " + (connected ? serverName : "Подключение")
    component SettingsButton: ToolIcon {
        glyph:"\uf3e2"
        hint:updates.available?"Настройки · Доступно обновление":"Настройки"
        onClicked:soundDialog.open()
        Rectangle {
            visible:!!updates.available;z:3
            width:12;height:12;radius:6;color:win.accent;border.color:win.surface;border.width:2
            anchors.top:parent.top;anchors.right:parent.right;anchors.margins:1
        }
    }
    component UpdateButton: Action {
        main:updates.available!==""
        text:main?"Обновление":"Версия "+updates.version
        onClicked:updateDialog.open()
    }
    Popup {
        id:updateDialog;anchors.centerIn:Overlay.overlay;modal:true;width:Math.min(win.width-40,820);height:Math.min(win.height-40,720);padding:26
        background:Rectangle {color:surface;radius:16;border.color:line}
        contentItem:ColumnLayout {
            spacing:16
            LabelText {text:"Remote  "+updates.version;font.pixelSize:21;font.bold:true}
            LabelText {text:updates.status||"Проверка обновлений при запуске";Layout.fillWidth:true;wrapMode:Text.Wrap;color:dim}
            LabelText {text:"Список изменений";font.weight:Font.DemiBold}
            Flickable {
                Layout.fillWidth:true;Layout.fillHeight:true;clip:true;contentHeight:changeLog.height
                ScrollBar.vertical:ScrollBar {}
                LabelText {id:changeLog;width:parent.width-14;text:updates.notes;textFormat:Text.MarkdownText;wrapMode:Text.Wrap}
            }
            LabelText {visible:!!updates.available;Layout.fillWidth:true;wrapMode:Text.Wrap
                text:"После загрузки Remote перезапустится. Текущий звонок завершится. Аккаунты и настройки сохранятся."}
            RowLayout {
                Action {text:"Проверить";enabled:!updates.busy;onClicked:updates.check()}
                Item {Layout.fillWidth:true}
                Action {text:"Закрыть";onClicked:updateDialog.close()}
                Action {visible:!!updates.available;main:true;enabled:!updates.busy;text:"Установить";onClicked:updates.install()}
            }
        }
    }
    font.family: "Segoe UI"
    property bool connected: false
    property bool busy: false
    property bool registerMode: false
    property bool admin: false
    property bool creator:false
    component Crown: Canvas {
        id:crown
        implicitWidth:18;implicitHeight:18
        onPaint:{
            const c=getContext("2d")
            c.reset()
            c.fillStyle=dark?"#ffd269":"#dc9209"
            c.strokeStyle=c.fillStyle;c.lineWidth=2;c.lineJoin="round";c.lineCap="round"
            c.beginPath();c.moveTo(3.5,12);c.lineTo(2,5);c.lineTo(6,8);c.lineTo(9,3)
            c.lineTo(12,8);c.lineTo(16,5);c.lineTo(14.5,12);c.closePath();c.fill();c.stroke()
            c.beginPath();c.moveTo(4.5,15);c.lineTo(13.5,15);c.stroke()
        }
        Connections {target:win;function onDarkChanged(){crown.requestPaint()}}
        Accessible.name:"Создатель"
    }
    property bool closed: false
    property string registration:"open"
    property string issuedCode:""
    property double codeUntil:0
    property string moderationInfo:""
    property var limits:({})
    property double serverClock:0
    property double clockOffset:0
    readonly property var modeKeys:["open","invite","closed"]
    readonly property var modeNames:["Открытая","По приглашениям","Закрытая"]
    readonly property var features:["voice","text","screen","camera"]
    readonly property var featureNames:["Голосовой канал","Сообщения и файлы","Показ экрана","Веб-камера"]
    function restriction(id,key){
        const expiry=limits[id]?.[key]||0
        return expiry===-1||expiry>serverClock?expiry:0
    }
    function restrictionText(n){return n===-1?"Бессрочно":n?"До "+memberDate(n,true):"Доступно"}
    Timer {
        interval:1000;repeat:true;running:connected&&(!!issuedCode||Object.keys(limits).length>0)
        onTriggered:{serverClock=Date.now()+clockOffset;if(codeUntil<=serverClock)issuedCode=""}
    }
    readonly property bool textLocked:!!restriction(me,"text")
    readonly property bool voiceLocked:!!restriction(me,"voice")
    readonly property bool screenLocked:!!restriction(me,"screen")
    readonly property bool cameraLocked:!!restriction(me,"camera")
    property bool expanded: false
    property bool videoFull: false
    property bool wasMaximized: false
    property bool wasExpanded: false
    function setVideoFull(value) {
        if(videoFull===value || (value && (!connected || !focusFeed || focusFeed==="V"+me)))return
        if(value){
            wasMaximized=visibility===Window.Maximized
            wasExpanded=expanded
            videoFull=true
            expanded=true
            win.showFullScreen()
        }else{
            videoFull=false
            expanded=wasExpanded
            if(wasMaximized)win.showMaximized()
            else win.showNormal()
        }
        hideTools.restart()
    }
    Shortcut { sequence:"Escape";enabled:win.videoFull;onActivated:win.setVideoFull(false) }

    property var offlineNames: []
    readonly property var voicePeople: people.filter(p=>p.voice)
    property string error: ""
    property string serverName: ""
    property string me: ""
    property var people: []
    property var avatars:({})
    property string profileInfo:""
    property string roomIcon:""
    property string roomBanner:""
    readonly property var profilePalette:dark
        ? ["#b69aff","#91b7ff","#61d8e7","#5bdfb8","#a0d96b","#f3d16f","#ffab75","#ff8998","#f59dda","#c2cbe1"]
        : ["#6442bf","#305eb1","#087385","#087455","#497522","#936900","#a94c16","#bc3347","#a43683","#51627e"]
    readonly property var profiles: {
        const result=Object.create(null)
        for(const p of people.concat(offlineNames))if(p.id)result[p.id]=p
        return result
    }
    function nickColor(id){return profilePalette[(profiles[id]?.colorIndex||1)-1]||accent}
    function memberDate(value,withTime=false){
        return value?Qt.formatDateTime(new Date(value),withTime?"dd.MM.yyyy · HH:mm":"dd.MM.yyyy"):"Нет данных"
    }
    component ServerHeader: Rectangle {
        id:headerCard
        required property string title
        required property string logo
        required property string banner
        radius:14;color:Qt.darker(win.brandColor,1.6);clip:true
        gradient:Gradient {
            orientation:Gradient.Horizontal
            GradientStop {position:0;color:Qt.darker(win.brandColor,1.4)}
            GradientStop {position:1;color:Qt.lighter(win.brandColor,1.1)}
        }
        Image {
            anchors.fill:parent;mipmap:true
            source:headerCard.banner&&width>0&&height>0?hub.roundBanner(headerCard.banner,Math.round(width),Math.round(height),headerCard.radius):""
        }
        Rectangle {
            anchors.fill:parent;radius:parent.radius
            gradient:Gradient {
                GradientStop {position:0;color:"#050d0924"}
                GradientStop {position:1;color:"#ea110e26"}
            }
        }
        RowLayout {
            anchors.left:parent.left;anchors.right:parent.right;anchors.bottom:parent.bottom;anchors.margins:12;spacing:10
            Rectangle {
                Layout.preferredWidth:44;Layout.preferredHeight:44;radius:13;color:win.brandColor
                LabelText {anchors.centerIn:parent;visible:!headerCard.logo;text:headerCard.title.slice(0,1).toUpperCase();font.pixelSize:21;font.bold:true;color:"white"}
                Image {anchors.fill:parent;source:headerCard.logo;mipmap:true}
            }
            LabelText {text:headerCard.title;Layout.fillWidth:true;font.pixelSize:17;font.bold:true;color:"white";wrapMode:Text.Wrap;maximumLineCount:2;elide:Text.ElideRight;textFormat:Text.PlainText}
        }
    }
    component ServerBadge: Rectangle {
        required property var entry
        width:42;height:42;radius:12;color:Qt.alpha(win.accent,0.17)
        LabelText {anchors.centerIn:parent;visible:!parent.entry.icon;text:(parent.entry.name||"?").slice(0,1).toUpperCase();font.pixelSize:19;color:accent;font.bold:true}
        Image {anchors.fill:parent;source:parent.entry.icon?hub.roundAvatar(parent.entry.icon):"";mipmap:true}
    }
    component VoiceState:RowLayout {
        required property var who
        property bool overlayMode:false
        spacing:4
        LabelText {font.family:bootstrap.name;text:who.mute?"\uf48e":"\uf48d";font.pixelSize:12;color:who.mute?negative:positive}
        LabelText {font.family:bootstrap.name;text:"\uf413";font.pixelSize:12;color:who.deaf?negative:overlayMode?"white":dim}
        LabelText {visible:!!who.screen;font.family:bootstrap.name;text:"\uf301";font.pixelSize:13;color:positive}
        LabelText {visible:!!who.camera;font.family:bootstrap.name;text:"\uf21c";font.pixelSize:13;color:positive}
    }
    component Photo: Rectangle {
        required property string uid
        property string nick:uid
        property bool highlight:true
        property int initialSize:14
        color:tint;radius:width*.28;clip:true
        Rectangle {anchors.fill:parent;z:2;visible:parent.highlight&&joined&&speakers.includes(parent.uid)
            border.color:positive;border.width:3;radius:parent.radius;color:"transparent"}
        LabelText {visible:!avatars[parent.uid];anchors.centerIn:parent;text:parent.nick.slice(0,1).toUpperCase();font.pixelSize:parent.initialSize;font.bold:true;color:nickColor(parent.uid)}
        Image {anchors.fill:parent;fillMode:Image.PreserveAspectCrop;source:avatars[parent.uid]||"";mipmap:true}
    }
    property var bans: []
    property string sharing: ""
    property int selected: -1
    property int accountRevision:0
    readonly property bool savedLogin: {
        const revision=accountRevision
        return !registerMode && hub.stored(address.text,tls.text,login.text,matchingEntry()?scopeOf(matchingEntry()):roomField.text.trim())
    }
    property var servers: []
    ListModel { id: historyModel }
    property int depth:150
    property int attachmentLimit:100
    property bool searching:false
    property int fetchIndex:-1
    property string pendingMedia:""
    property bool pendingSave:false
    function mediaAction(id,save){
        pendingMedia=id;pendingSave=save
        runMediaAction()
    }
    function runMediaAction(){
        const id=pendingMedia
        if(!id)return
        for(let i=0;i<historyModel.count;i++){
            const item=historyModel.get(i)
            if(item.fileId!==id)continue
            pendingMedia=""
            if(!hub.mediaAction(id,item.fileName,item.fileBytes,pendingSave))pendingMedia=id
            return
        }
        pendingMedia=""
    }
    Timer {interval:120;running:connected&&!!pendingMedia&&!movingFile&&!pasteDialog.visible;repeat:true;onTriggered:runMediaAction()}
    Popup {
        id:mediaMenu;parent:Overlay.overlay;modal:true;focus:true;padding:5;width:185
        property string mediaId:""
        function at(id,pos){
            mediaId=id
            x=Math.max(6,Math.min(pos.x,win.width-width-6))
            y=Math.max(6,Math.min(pos.y,win.height-implicitHeight-6))
            open()
        }
        background:Rectangle {color:surface;border.color:line;radius:13}
        contentItem:Action {
            text:"Сохранить как…"
            onClicked:{const id=mediaMenu.mediaId;mediaMenu.close();mediaAction(id,true)}
        }
    }
    property real cacheSize:0
    function words(s){return s.toLowerCase().match(/[\p{L}\p{N}_]+/gu)||[]}
    function matches(row) {
        if(!searching)return true
        const sender=bySender.text.trim().toLowerCase().replace(/^@/,"")
        if(sender&&![row.uid.toLowerCase(),row.author.toLowerCase()].includes(sender))return false
        const terms=words(searchWords.text)
        if(!terms.length)return true
        const tokens=words(row.rawText)
        return terms.every(w=>tokens.includes(w))
    }
    function storageConfig(m){
        depth=m.storage?.Depth||150;attachmentLimit=m.storage?.MaxMB||100
        historyModel.clear()
        for(const msg of (m.history||[]))addMessage(msg)
        fetchIndex=historyModel.count-1
    }
    Timer {
        interval:300;repeat:true;running:connected&&!pendingMedia&&fetchIndex>=0&&!movingFile&&!pasteDialog.visible
        onTriggered:{
            while(fetchIndex>=0){
                const row=historyModel.get(fetchIndex--)
                if(!row||!row.fileId||row.attempted||!/\.(png|jpe?g|bmp|webp|gif|mp4|mov|mkv|avi|webm)$/i.test(row.fileName))continue
                if(hub.prefetch(row.fileId,row.fileName,row.fileBytes))historyModel.setProperty(fetchIndex+1,"attempted",true)
                else ++fetchIndex
                break
            }
        }
    }
    component LabelText: Text {
        color: ink; font.pixelSize: 14; font.family: "Segoe UI"
        elide: Text.ElideRight; textFormat: Text.PlainText
    }
    component Action: Button {
        id: a
        property bool main: false
        property bool danger: false
        implicitHeight: 39; leftPadding: 14; rightPadding: 14
        opacity: enabled ? 1 : .5
        contentItem: LabelText {
            text: a.text; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
            font.weight: Font.DemiBold
            color: a.main ? "white" : a.danger ? negative : ink
        }
        background: Rectangle {
            radius: 10
            color: a.main ? (a.hovered ? Qt.lighter(win.brandColor,1.15) : win.brandColor) : a.hovered ? win.hover : tint
        }
        onPressed: forceActiveFocus()
    }
    component Field: TextField {
        id: f
        implicitHeight: 46; Layout.fillWidth: true; leftPadding: 14
        color: ink; selectionColor: win.brandColor; placeholderTextColor: dim
        font.pixelSize: 15; selectByMouse: true
        background: Rectangle { radius: 10; color: win.input; border.color: f.activeFocus ? accent : line }
    }
    function choose(i) {
        selected=i
        registerMode=false
        const s=servers[i] || {}
        roomField.text=s.room||"";address.text=s.addr||""; tls.text=s.tls||""
        login.text=s.user||"";inviteInput.clear(); password.clear(); displayName.clear();error=""
        remember.checked=true
        if(i>=0)Qt.callLater(()=>serverList.positionViewAtIndex(i,ListView.Contain))
    }
    function saveList(a){
        servers=a;hub.save(JSON.stringify(a))
    }
    function forgetAccount(){
        const s=servers[selected]
        if(!s)return
        hub.forget(s.addr,s.tls,s.user,scopeOf(s))
        const a=servers.slice()
        a[selected]=Object.assign({},s,{user:"",autoLogin:false})
        saveList(a);accountRevision++;choose(selected)
        login.forceActiveFocus()
    }
    property int muteRevision:0
    function localMuted(id){const revision=muteRevision;return !!id&&connected&&hub.muted(id)}
    function goServer(i){
        serverDrawer.close()
        if(connected&&selected===i&&i>=0)return
        if(connected)switchServer()
        choose(i)
        if(i>=0&&savedLogin)enter()
    }
    function removeServer(i){
        const s=servers[i]
        if(!s)return
        if(selected===i&&connected)switchServer()
        if(s.user)hub.forget(s.addr,s.tls,s.user,scopeOf(s))
        const a=servers.slice();a.splice(i,1);saveList(a)
        if(i===selected)choose(a.length?0:-1)
        else if(i<selected)selected--
        accountRevision++
    }
    Drawer {
        id:serverDrawer;width:350;height:win.height;edge:Qt.LeftEdge;interactive:connected&&!videoFull&&!adminPanel.visible
        background:Rectangle {color:surface}
        ColumnLayout {
            anchors.fill:parent;anchors.margins:20;spacing:14
            LabelText {text:"Мои серверы";font.pixelSize:23;font.bold:true}
            ListView {
                Layout.fillHeight:true;Layout.fillWidth:true;spacing:10;model:servers;clip:true
                delegate:Rectangle {
                    width:ListView.view.width;height:70;radius:14;color:selected===index?tint:input
                    RowLayout {
                        anchors.fill:parent;anchors.margins:10;spacing:10
                        ServerBadge {entry:modelData;MouseArea {anchors.fill:parent;cursorShape:Qt.PointingHandCursor;onClicked:goServer(index)}}
                        Item {
                            Layout.fillWidth:true;Layout.fillHeight:true
                            Column {
                                anchors.centerIn:parent;width:parent.width;spacing:4
                                LabelText {text:modelData.name;width:parent.width;font.bold:true}
                                LabelText {text:modelData.addr;width:parent.width;color:dim;font.pixelSize:12}
                            }
                            MouseArea {anchors.fill:parent;onClicked:goServer(index)}
                        }
                        ToolIcon {glyph:"\uf5dd";hint:"Удалить из списка";danger:true;onClicked:{removeConfirm.idx=index;removeConfirm.open()}}
                    }
                }
            }
            Action {text:"+  Добавить сервер";Layout.fillWidth:true;main:true;onClicked:goServer(-1)}
            Action {text:"Remote Admin";Layout.fillWidth:true;onClicked:{serverDrawer.close();adminPanel.openPanel()}}
            Action {text:"Экран входа";Layout.fillWidth:true;onClicked:{serverDrawer.close();switchServer()}}
        }
    }
    Popup {
        id:removeConfirm;property int idx:-1;modal:true;anchors.centerIn:Overlay.overlay;padding:20
        background:Rectangle {radius:14;color:surface}
        contentItem:ColumnLayout{
            LabelText {text:"Удалить сервер из списка и забыть вход?"}
            RowLayout {
                Action {text:"Отмена";onClicked:removeConfirm.close()}
                Action {text:"Удалить";danger:true;onClicked:{removeServer(removeConfirm.idx);removeConfirm.close()}}
            }
        }
    }
    function switchServer(){
        const a=servers.slice()
        if(a[selected]){a[selected].autoLogin=false;saveList(a)}
        hub.closeRoom("")
    }
    function acceptLogin(id,saved){
        const a=servers.slice()
        const s=a[selected]
        if(!s)return
        if(s.user&&s.user.toLowerCase()!==id)hub.forget(s.addr,s.tls,s.user,scopeOf(s))
        for(let i=0;i<a.length;i++){
            a[i].last=i===selected
            a[i].autoLogin=i===selected&&saved
        }
        s.name=serverName;s.room=serverName;roomField.text=serverName;s.user=saved?id:""
        saveList(a);accountRevision++
        login.text=s.user
        if(remember.checked&&!saved)notice="Не удалось сохранить аккаунт на этом ПК"
    }
    function scopeOf(s){
        return s?.sid?"remote-server-id:"+s.sid+":saved-account-version-2":(s?.room||"")
    }
    function matchingEntry(){
        const s=servers[selected]
        return s&&s.addr===address.text.trim()&&(s.tls||"")===tls.text.trim()&&(s.room||"")===roomField.text.trim()?s:null
    }
    function persist(m){
        const a=servers.slice()
        const addr=address.text.trim(),tlsName=tls.text.trim()
        const existing=a.findIndex(s=>s.addr===addr&&(s.tls||"")===tlsName&&(m.serverId&&s.sid?s.sid===m.serverId:s.room===m.name))
        if(existing>=0)selected=existing
        else if(!matchingEntry())selected=a.length
        const old=a[selected]
        const same=!!old
        const keep=same&&(!m.serverId||old.sid===m.serverId||m.op==="welcome")
        const entry={icon:m.icon??old?.icon??"",sid:m.serverId||"",room:m.name,name:m.name,addr:addr,tls:tlsName,user:keep?old.user:"",last:!!(keep&&old.last),autoLogin:!!(keep&&old.autoLogin)}
        if(m.op==="serverInfo"&&same&&old.user&&!old.sid){
            entry.sid="";entry.room=old.room||"";entry.user=old.user;entry.last=old.last;entry.autoLogin=old.autoLogin
        }
        a[selected]=entry
        roomField.text=entry.room
        saveList(a)
    }
    function enter(lookup=false) {
        if(busy)return
        if(!address.text.trim()){error="Укажите адрес API";return}
        if(!lookup&&(!login.text.trim()||(!password.text&&!savedLogin))){error="Введите логин и пароль";return}
        const request={server:roomField.text.trim(),serverId:matchingEntry()?.sid||"",op:lookup?"lookup":registerMode?"register":"login"}
        if(!lookup)Object.assign(request,{login:login.text.trim(),password:password.text,name:displayName.text,code:registerMode?inviteInput.text.trim():""})
        hub.login(address.text,tls.text,request,!lookup&&remember.checked)
        busy=!error
    }
    property var typists:[]
    readonly property string typingLine:{
        const n=typists.length
        if(!n)return ""
        const first=people.find(p=>p.id===typists[0].id)?.name||typists[0].id
        if(n===1)return first+" печатает…"
        const rest=n-1
        const ending=rest%10>=2&&rest%10<=4&&!(rest%100>=12&&rest%100<=14)?"человека":"человек"
        return first+" и ещё "+rest+" "+ending+" печатают…"
    }
    function typingStatus(id,active){
        if(!id||id===me)return
        const next=typists.filter(p=>p.until>Date.now())
        const i=next.findIndex(p=>p.id===id)
        if(active){
            const entry={id:id,until:Date.now()+4200}
            if(i<0)next.push(entry)
            else next[i]=entry
        }else if(i>=0)next.splice(i,1)
        typists=next
    }
    Timer {interval:350;repeat:true;running:typists.length>0
        onTriggered:if(typists.some(p=>p.until<=Date.now()))typists=typists.filter(p=>p.until>Date.now())
    }
    property bool movingFile:false
    property int alerts:hub.sound("notifications",1)
    property int toastCorner:hub.sound("toastCorner",3)
    property int audioAlerts:hub.sound("audioAlerts",hub.sound("notifications",2))
    property string replying:""
    property string jumped:""
    readonly property var chatMembers:{
        const map=Object.create(null)
        const members=people.concat(offlineNames).filter(p=>p.id)
        for(const p of members)map[p.name.toLowerCase()]={id:p.id,name:p.name,color:String(nickColor(p.id))}
        for(const p of members)map[p.id.toLowerCase()]={id:p.id,name:p.name,color:String(nickColor(p.id))}
        return map
    }
    function messagePreview(text){return text.replace(/\|\|[^\n]*?\|\|/g,"[Спойлер]").replace(/\s+/g," ").trim().slice(0,120)}
    function original(mid){
        if(!mid)return null
        for(let i=historyModel.count-1;i>=0;--i){
            const row=historyModel.get(i)
            if(row.mid===mid)return {index:i,author:row.author,body:messagePreview(row.rawText)}
        }
        return null
    }
    function jumpTo(mid){
        const row=original(mid)
        if(!row){notice="Сообщение больше недоступно";return}
        followEnd.stop();searching=false;backToChat()
        Qt.callLater(()=>{
            messages.cancelFlick();messages.forceLayout()
            messages.positionViewAtIndex(row.index,ListView.Center)
            jumped=mid;fadeJump.restart()
        })
    }
    Timer {id:fadeJump;interval:1600;onTriggered:jumped=""}
    function scrollDown(){
        messages.cancelFlick()
        followEnd.restart()
        Qt.callLater(messages.scrollToLatest)
    }
    Timer {id:followEnd;interval:320;onTriggered:messages.scrollToLatest()}
    Window {
        id:toast;title:"Remote · Сообщение";transientParent:null
        flags:Qt.Tool|Qt.FramelessWindowHint|Qt.WindowStaysOnTopHint|Qt.WindowDoesNotAcceptFocus
        color:"transparent";width:348;height:112
        property string author:""
        property string preview:""
        property string sender:""
        property string mid:""
        property bool mention:false
        function present(msg,tag){
            author=msg.name;preview=messagePreview(msg.text||msg.filename||"Вложение");sender=msg.id;mid=msg.mid||"";mention=tag
            visible=true;place();dismiss.restart()
        }
        function place(){if(visible)hub.keepOverlay(toast,toastCorner%2,toastCorner<2?0:100,false)}
        Connections {target:win;function onToastCornerChanged(){toast.place()}}
        Timer {id:dismiss;interval:5500;onTriggered:toast.hide()}
        Rectangle {
            anchors.fill:parent;anchors.margins:4;radius:15;color:surface
            border.color:toast.mention?accent:line
            RowLayout {
                anchors.fill:parent;anchors.margins:14;spacing:12
                Photo {uid:toast.sender;nick:toast.author;highlight:false;Layout.preferredWidth:40;Layout.preferredHeight:40}
                ColumnLayout {
                    Layout.fillWidth:true;Layout.minimumWidth:0;spacing:3
                    LabelText {text:(toast.mention?"Упоминание · ":"")+serverName;color:dim;font.pixelSize:12;Layout.fillWidth:true;Layout.minimumWidth:0}
                    LabelText {text:toast.author;color:nickColor(toast.sender);font.bold:true;Layout.fillWidth:true;Layout.minimumWidth:0}
                    LabelText {text:toast.preview;wrapMode:Text.Wrap;maximumLineCount:2;Layout.fillWidth:true;Layout.minimumWidth:0}
                }
            }
            MouseArea {anchors.fill:parent;cursorShape:Qt.PointingHandCursor;onClicked:{
                toast.hide()
                if(win.visibility===Window.Minimized)win.showNormal();else win.show()
                win.raise();win.requestActivate();jumpTo(toast.mid)
            }}
            ToolIcon {anchors.right:parent.right;anchors.top:parent.top;anchors.margins:5;glyph:"\uf659";hint:"Закрыть";implicitHeight:26;size:14;onClicked:toast.hide()}
        }
    }
    function addMessage(m,live=false) {
        const mine=m.id===me
        const follow=!live||mine||messages.atYEnd||followEnd.running
        if(live&&mine)searching=false
        if(live&&!mine){
            const tag=hub.formatChat(m.text||"",chatMembers,me,false).mentioned
            if(alerts===2||(alerts===1&&tag))toast.present(m,tag)
            if(audioAlerts===2||(audioAlerts===1&&tag))hub.messageSound(tag)
        }
        historyModel.append({attempted:false,localUrl:"",poster:"",rawText:(m.text||"")+" "+(m.filename||""),removed:!!m.removed,mid:m.mid||"",uid:m.id,author:m.name,replyId:m.reply||"",sourceText:m.text||"",fileId:m.file||"",fileName:m.filename||"",fileBytes:m.size||0,thumb:m.thumb||"",whenText:Qt.formatTime(new Date(m.time),"hh:mm"),own:m.id===me})
        if(historyModel.count>depth)historyModel.remove(0)
        if(live&&m.file)fetchIndex=historyModel.count-1
        if(follow)scrollDown()
    }
    Connections {
        id:roomEvents;target: hub
        function onDisplaysChanged(){displayOptions=hub.displays();voiceOverlay.place()}
        function onMediaFailed(){
            if(joined)toggleJoin()
            notice="Не удалось подключиться к медиасерверу WebRTC. Проверьте доступность UDP."
        }
        function onDevicesChanged(out,ok){
            const picker=out?outputPicker:device
            picker.model=hub.devices(out)
            picker.currentIndex=hub.deviceIndex(out)
            if(!out)refreshMic()
            if(!ok)notice="Устройство вывода недоступно. Проверьте настройки звука."
        }
        function onShortcut(index,down){
            if(index===2){talking=down;return}
            if(!joined||soundDialog.visible||adminPanel.visible||captureKey>=0)return
            if(index===0&&!deaf)toggleMic()
            if(index===1)toggleDeaf()
        }
        function onConfirmPaste(names,preview){
            pasteDialog.names=names;pasteDialog.preview=preview;pasteDialog.open()
        }
        function onFileStatus(busy,text){movingFile=busy;transferStatus=busy?text:"";notice=busy?"":text}
        function onLatency(ms){ping=ms}
        function onSnapshot(key,image,blur){if(feeds.includes(key)){let map=Object.assign({},shots);map[key]={image:image,blur:blur};shots=map}}
        function onPosterReady(id,jpeg){
            for(let i=0;i<historyModel.count;i++){
                const row=historyModel.get(i)
                if(row.fileId===id&&row.localUrl){historyModel.setProperty(i,"poster",jpeg);break}
            }
        }
        function onCached(id,url){
            for(let i=0;i<historyModel.count;i++)if(historyModel.get(i).fileId===id)historyModel.setProperty(i,"localUrl",url.toString())
            if(soundDialog.visible)cacheSize=hub.cacheBytes(false)
        }
        function onFileSaved(url){roomEvents.openMedia(url)}
        function openMedia(url){
            const path=url.toString().toLowerCase()
            if(/\.(mp4|mov|mkv|webm|avi)$/.test(path)){viewer.movie=true;player.source=url;viewer.open();player.play()}
            else if(/\.(png|jpe?g|bmp|webp|gif)$/.test(path)){viewer.movie=false;photoView.source=url;viewer.open()}
        }
        function onNote(text){notice=text}
        function onStats(text){metrics=text}
        function onEnded(){presenting=false;metrics=""}
        function onCameraEnded(){cameraOn=false}
        function onOffline(why){
            toast.hide();replying="";jumped="";followEnd.stop()
            typists=[];composer.stopTyping();joined=false;deaf=false;micOn=false;presenting=false;notice="";shareDialog.close();camDialog.close();cameraOn=false
            win.setVideoFull(false);sharing=""
            busy=false;connected=false;offlineNames=[];soundDialog.close();expanded=false;error=why;admin=false
            limits={};issuedCode="";moderationInfo="";staffPassword.clear();staffLogin.clear();staffName.clear()
            limitDialog.close();deleteDialog.close();registration="open"
            mediaMenu.close();pendingMedia="";ping=-1;previewQueue=[];fetchIndex=-1;searching=false;searchWords.clear();bySender.clear();historyModel.clear();people=[];bans=[];avatars={};roomIcon="";roomBanner="";profileInfo="";serverDrawer.close();viewer.close();pasteDialog.close();composer.clear();creator=false;memberMenu.close()
        }
        function onEventData(m) {
            switch(m.op){
            case "limits":
                clockOffset=m.now-Date.now();serverClock=m.now;limits=m.items
                if(voiceLocked&&joined)toggleJoin()
                if(screenLocked){shareDialog.close();if(presenting)hub.stopShare()}
                if(cameraLocked){camDialog.close();if(cameraOn)hub.stopCamera()}
                if(textLocked){pasteDialog.close();composer.stopTyping()}
                break
            case "invite":
                if(admin){issuedCode=m.code;codeUntil=m.expires;moderationInfo=""}
                break
            case "accountDeleted":
                forgetAccount();hub.closeRoom("Аккаунт удалён");break
            case "userDeleted":{
                if(toast.sender===m.id)toast.hide()
                for(let j=historyModel.count-1;j>=0;--j)if(historyModel.get(j).uid===m.id)historyModel.remove(j)
                const nextAvatars=Object.assign({},avatars);delete nextAvatars[m.id];avatars=nextAvatars
                if(memberMenu.targetId===m.id)memberMenu.close()
                if(limitDialog.uid===m.id)limitDialog.close()
                break
            }
            case "removed":
                if(replying===m.mid)replying=""
                if(toast.mid===m.mid)toast.hide()
                for(let k=historyModel.count-1;k>=0;--k)if(historyModel.get(k).mid===m.mid){historyModel.remove(k);break}
                break
            case "appearance":
                roomIcon=m.icon?hub.roundAvatar(m.icon):""
                if(connected&&servers[selected]&&(servers[selected].icon||"")!==(m.icon||"")){
                    const entries=servers.slice()
                    entries[selected]=Object.assign({},entries[selected],{icon:m.icon||""})
                    saveList(entries)
                }
                roomBanner=m.banner||""
                break
            case "avatar":{
                const copy=Object.assign({},avatars)
                copy[m.id]=m.data?hub.roundAvatar(m.data):""
                avatars=copy;break
            }
            case "profileResult":
                profileInfo=m.text;notice=m.text
                if(["invite","createAccount","deleteAccount","limit"].includes(m.action))moderationInfo=m.text
                if(m.action==="createAccount"&&m.ok){staffLogin.clear();staffName.clear();staffPassword.clear()}
                if(m.action==="deleteSelf"&&!m.ok)deleteDialog.problem=m.text
                
                break
            case "serverInfo":persist(m);busy=false;error="Сервер сохранён";break
            case "welcome":
                persist(m)
                busy=false;connected=true;admin=m.admin;creator=!!m.creator;me=m.id;serverName=m.name
                voiceTimes=hub.voiceTime()
                acceptLogin(m.id,!!m.remembered)
                password.clear();inviteInput.clear();registerMode=false
                Qt.callLater(()=>composer.forceActiveFocus())
                storageConfig(m)
                break
            case "people":
                people=m.list
                typists=typists.filter(t=>people.some(p=>p.id===t.id))
                offlineNames=m.offlineMembers||(m.offline||[]).map(name=>({name:name,away:true}))
                const self=people.find(p=>p.id===me)
                admin=!!self?.admin;creator=!!self?.creator
                if(!admin){if(soundDialog.tab==="Модерация")soundDialog.tab="Звук";memberMenu.close();bans=[]}
                sharing=m.stream;closed=m.closed;serverName=m.name
                registration=m.mode||(closed?"closed":"open")
                if(!admin||registration!=="invite")issuedCode=""
                if(!admin||registration!=="closed")staffPassword.clear()
                if(!admin)limitDialog.close()
                if(connected&&servers[selected]?.sid&&servers[selected].name!==m.name){
                    const a=servers.slice()
                    a[selected]=Object.assign({},a[selected],{name:m.name,room:m.name})
                    roomField.text=m.name;saveList(a)
                }
                break
            case "bans": bans=m.list;break
            case "typing":typingStatus(m.id,m.value);break
            case "idle":if(joined)toggleJoin();notice="Отключено за неактивность";break
            case "reloadChat":storageConfig(m);break
            case "chat":typingStatus(m.id,false);addMessage(m,true);break
            case "clear": replying="";toast.hide();historyModel.clear();break
            }
        }
    }
    Component.onCompleted: {
        if(hub.saved())servers=JSON.parse(hub.saved()).map(s=>Object.assign({},s,{name:s.sid?s.name:(s.room||s.addr)}))
        const last=servers.findIndex(s=>s.last)
        choose(last>=0?last:servers.length?0:-1)
        if(last>=0&&servers[last].autoLogin&&savedLogin)Qt.callLater(()=>{if(selected===last&&savedLogin)enter()})
    }
    Rectangle {
        anchors.fill: parent; visible: !connected
        color:win.color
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
                            LabelText { text:modelData.addr;color:dim;width:parent.width }
                        }
                        MouseArea { anchors.fill:parent;enabled:!busy;onClicked:choose(index);cursorShape:Qt.PointingHandCursor }
                    }
                }
                Action { text:"+   Добавить сервер";enabled:!busy;onClicked:choose(-1) }
                Action {text:"Remote Admin";enabled:!busy;onClicked:adminPanel.openPanel()}
                LabelText { text:"Учётные записи хранятся на каждом\nсервере отдельно.";color:dim;lineHeight:1.35 }
            }
            Rectangle {
                Layout.preferredWidth: 470;Layout.fillWidth:true; implicitHeight:form.implicitHeight+56
                radius:22;color:surface;border.color:line
                ColumnLayout {
                    id:form;anchors.fill:parent;anchors.margins:28;spacing:registerMode?6:10;enabled:!busy
                    RowLayout {
                        LabelText { text:selected<0?"Новый сервер":registerMode?"Регистрация":"Вход на сервер";font.pixelSize:25;font.weight:Font.DemiBold;Layout.fillWidth:true }
                        Action { text:"Удалить";danger:true;visible:selected>=0;onClicked:{
                            let a=servers.slice();const old=a.splice(selected,1)[0]
                            if(old.user)hub.forget(old.addr,old.tls,old.user,scopeOf(old))
                            saveList(a);accountRevision++;choose(a.length?0:-1)
                        }}
                    }
                    Field {id:roomField;placeholderText:"Имя сервера (пусто для основного)";maximumLength:40;onTextEdited:password.clear()}
                    Field { id:address;placeholderText:"Домен или IP:порт";onTextEdited:password.clear() }
                    Field { id:tls;visible:/^[0-9.]+(:[0-9]+)?$/.test(address.text)||address.text.startsWith("[");placeholderText:"Домен сертификата TLS для IP";onTextEdited:password.clear() }
                    RowLayout {
                        Action { text:"Сохранить сервер";onClicked:enter(true) }
                        Item { Layout.fillWidth:true }
                        Action { text:registerMode?"К входу":"Регистрация";onClicked:{registerMode=!registerMode;error="";password.clear()} }
                    }
                    Item { implicitHeight:5 }
                    Field { id:login;placeholderText:"Логин";maximumLength:32;onTextEdited:password.clear();onAccepted:enter() }
                    Field {id:inviteInput;visible:registerMode;placeholderText:"Код приглашения (если нужен)";maximumLength:64}
                    Field { id:displayName;visible:registerMode;placeholderText:"Отображаемое имя";maximumLength:32 }
                    Field { id:password;echoMode:TextInput.Password;placeholderText:savedLogin?"Пароль сохранён":"Пароль · от 8 символов";onAccepted:enter() }
                    RowLayout {
                        RemoteCheck {id:remember;checked:true;text:"Запомнить аккаунт";ToolTip.visible:hovered;ToolTip.text:"Автоматически входить при запуске Remote"}
                        Item {Layout.fillWidth:true}
                        Action {visible:!registerMode&&selected>=0&&!!servers[selected]?.user;text:"Забыть";onClicked:forgetAccount()}
                    }
                    LabelText { visible:!!error;text:error;color:error==="Сервер сохранён"?accent:negative;wrapMode:Text.Wrap;Layout.fillWidth:true;maximumLineCount:2 }
                    Action { main:true;Layout.fillWidth:true;implicitHeight:48;text:busy?"Подключение…":registerMode?"Создать аккаунт":"Войти";onClicked:enter() }
                }
            }
        }
    }
    RowLayout {
        anchors.fill:parent;anchors.margins:expanded?0:14;spacing:12;visible:connected
        Rectangle {
            visible:!expanded;Layout.preferredWidth:238;Layout.fillHeight:true;color:surface;radius:16
            ColumnLayout {
                anchors.fill:parent;anchors.margins:16;spacing:14
                ServerHeader {
                    title:serverName;logo:roomIcon;banner:roomBanner;Layout.fillWidth:true
                    Layout.preferredHeight:Math.max(84,Math.min(112,win.height*0.135))
                    Button {
                        id:serverSwitch;anchors.fill:parent;hoverEnabled:true
                        Accessible.name:"Мои серверы"
                        ToolTip.visible:hovered;ToolTip.delay:450;ToolTip.text:"Мои серверы"
                        background:Rectangle {radius:14;color:serverSwitch.hovered?"#16ffffff":"transparent";border.width:serverSwitch.visualFocus?2:0;border.color:accent}
                        contentItem:Item {}
                        HoverHandler {cursorShape:Qt.PointingHandCursor}
                        onClicked:serverDrawer.open()
                        Keys.onReturnPressed:serverDrawer.open()
                    }
                }
                Button {
                    Layout.fillWidth:true;implicitHeight:26;enabled:joined||!voiceLocked
                    contentItem:LabelText {text:"ГОЛОСОВОЙ ЧАТ   |   "+voicePeople.length+"    ›";color:voiceSpace?accent:dim;font.pixelSize:12;font.bold:true}
                    background:Rectangle {radius:9;color:parent.hovered?tint:"transparent"}
                    onClicked:openVoice()
                }
                Rectangle {
                    visible:!!firstScreen;Layout.fillWidth:true;implicitHeight:Math.min(win.height*.14,112);radius:12;color:input
                    Image {anchors.fill:parent;anchors.margins:3;fillMode:Image.PreserveAspectFit;source:shots[firstScreen]?.image||""}
                    LabelText {anchors.centerIn:parent;font.family:bootstrap.name;text:"\uf341";font.pixelSize:22;color:shots[firstScreen]?"white":ink}
                    MouseArea {anchors.fill:parent;cursorShape:Qt.PointingHandCursor;onClicked:openVoice()}
                }
                ListView {
                    Layout.fillHeight:true;Layout.fillWidth:true;model:voicePeople;clip:true;spacing:12
                    LabelText {visible:!voicePeople.length;text:"Здесь пока никого нет";color:dim;font.pixelSize:13}
                    delegate:ColumnLayout {
                        id:person
                        width:ListView.view.width;spacing:2
                        readonly property var who:modelData
                        RowLayout {
                            Layout.fillWidth:true;spacing:10
                            Photo {uid:person.who.id;nick:person.who.name;width:36;height:36}
                            ColumnLayout {
                                Layout.fillWidth:true;spacing:1
                                RowLayout {
                                    spacing:4;Layout.fillWidth:true
                                    LabelText {text:person.who.name;font.weight:Font.DemiBold;Layout.fillWidth:true;Layout.minimumWidth:0;elide:Text.ElideRight;MemberClick {who:person.who}}
                                    Crown {visible:!!person.who.creator}
                                    VoiceState {who:person.who}
                                }
                            }
                        }
                        RowLayout {
                            visible:person.who.voice&&person.who.id!==me;Layout.fillWidth:true
                            LabelText {visible:!!person.who.screen;text:"Голос";color:dim;font.pixelSize:12;Layout.preferredWidth:42}
                            Level {id:personal;enabled:!win.localMuted(person.who.id);objectName:"personalVolume";Layout.fillWidth:true;from:0;to:400;live:true;value:hub.volume(person.who.id);onMoved:hub.setVolume(person.who.id,Math.round(value));Accessible.name:"Громкость "+person.who.name}
                            LabelText {text:personal.enabled?Math.round(personal.value)+" %":"Мут";font.pixelSize:12;color:dim;Layout.preferredWidth:44}
                        }
                        RowLayout {
                            visible:!!person.who.screen&&person.who.id!==me;Layout.fillWidth:true
                            LabelText {text:"Экран";color:dim;font.pixelSize:12;Layout.preferredWidth:42}
                            ScreenLevel {id:screenAudio;member:person.who.id}
                            LabelText {text:Math.round(screenAudio.value)+" %";font.pixelSize:12;color:dim;Layout.preferredWidth:44}
                        }
                    }
                }

                GridLayout {
                    columns:2;Layout.fillWidth:true;rowSpacing:2
                    LabelText {visible:joined;text:"Сессия";color:dim;font.pixelSize:12;Layout.fillWidth:true}
                    LabelText {visible:joined;text:clockText(voiceTimes[0]);color:positive;font.pixelSize:13;Layout.alignment:Qt.AlignRight}
                    LabelText {text:"Всего в голосовом";color:dim;font.pixelSize:12;Layout.fillWidth:true}
                    LabelText {text:clockText(voiceTimes[1]);font.pixelSize:13;Layout.alignment:Qt.AlignRight}
                }
                Rectangle {
                    Layout.fillWidth:true;id:voicePanel;implicitHeight:joined?151:62;color:input;radius:13;border.color:line
                    ColumnLayout {
                        anchors.fill:parent;anchors.margins:9;spacing:7
                        RowLayout {
                            visible:win.joined;Layout.fillWidth:true;spacing:8
                            Rectangle {
                                id:pingBadge
                                readonly property color signalColor:ping<0?dim:ping<150?positive:negative
                                implicitHeight:32;implicitWidth:pingRow.implicitWidth+20;radius:11
                                color:Qt.alpha(signalColor,dark ? 0.13 : 0.09);border.color:Qt.alpha(signalColor,.23)
                                RowLayout {
                                    id:pingRow;anchors.centerIn:parent;spacing:7
                                    LabelText {font.family:bootstrap.name;text:"\uf61c";font.pixelSize:22;rotation:15;transformOrigin:Item.Center;color:pingBadge.signalColor}
                                    LabelText {font.pixelSize:14;font.weight:Font.DemiBold;color:pingBadge.signalColor;text:ping<0?"— мс":ping>999?"999+ мс":ping+" мс"}
                                }
                            }
                            Item {Layout.fillWidth:true}
                            ToolIcon {voiceControl:true;
                                visible:joined;glyph:"\uf5bf";hint:"Выйти из голосового";danger:true
                                implicitWidth:30;implicitHeight:pingBadge.implicitHeight;size:16
                                onClicked:toggleJoin()
                            }
                        }
                        RowLayout {
                            Layout.fillWidth:true;spacing:6
                            Action {visible:!joined;enabled:!voiceLocked;Layout.fillWidth:true;leftPadding:4;rightPadding:4;main:true;text:voiceLocked?"Голос ограничен":"Подключиться";onClicked:toggleJoin()}
                            ToolIcon {voiceControl:true;
                                visible:joined;enabled:!screenLocked;objectName:"shareButton"
                                Layout.fillWidth:true;glyph:"\uf301";active:presenting

                                hint:presenting?"Остановить показ"+(metrics?"\n"+metrics:""):"Демонстрация экрана"
                                onClicked:toggleShare()
                            }
                            ToolIcon {voiceControl:true;
                                id:cameraToggle;visible:joined;enabled:!cameraLocked;Layout.fillWidth:true;implicitWidth:32;active:cameraOn
                                glyph:"\uf21c";hint:cameraOn?"Остановить камеру":"Включить камеру"
                                onClicked:{
                                    if(cameraOn)hub.stopCamera()
                                    else{cameraList.model=hub.cameras();cameraList.currentIndex=0;camDialog.open()}
                                }
                            }
                            ToolIcon {
                                voiceControl:true;objectName:"noiseButton";Layout.fillWidth:joined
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
                    readonly property string nickname:people.find(p=>p.id===me)?.name||me
                    Accessible.name:"Настройки аккаунта · "+nickname
                    background:Rectangle {radius:13;color:accountCard.hovered?tint:input;border.color:accountCard.activeFocus?accent:line}
                    contentItem:RowLayout {
                        spacing:10
                        Photo {uid:me;nick:accountCard.nickname;Layout.preferredWidth:38;Layout.preferredHeight:38}
                        ColumnLayout {
                            spacing:1;Layout.fillWidth:true;Layout.minimumWidth:0
                            LabelText {text:accountCard.nickname;font.bold:true;Layout.fillWidth:true;Layout.minimumWidth:0;elide:Text.ElideRight}
                            LabelText {text:creator?"Создатель":admin?"Администратор":"Участник";color:dim;font.pixelSize:12}
                        }
                        SettingsButton {objectName:"settingsButton";implicitHeight:36;Layout.alignment:Qt.AlignRight|Qt.AlignVCenter}
                    }
                    onClicked:{soundDialog.tab="Аккаунт";soundDialog.open()}
                }
            }
        }
        Rectangle {
            id:stage;Layout.fillWidth:true;Layout.fillHeight:true
            Rectangle {
                visible:!!notice&&!videoFull&&!movingFile;z:5
                anchors.horizontalCenter:parent.horizontalCenter;anchors.bottom:parent.bottom;anchors.bottomMargin:76
                radius:12;color:tint;border.color:Qt.alpha(win.accent,.42)
                width:Math.min(stage.width-40,infoText.implicitWidth+34);height:infoText.height+20
                LabelText {
                    id:infoText;anchors.centerIn:parent;width:parent.width-32;text:notice
                    horizontalAlignment:Text.AlignHCenter;wrapMode:Text.Wrap;maximumLineCount:3
                }
                TapHandler {onTapped:notice=""}
            }
            color:videoFull?"black":surface;radius:videoFull?0:16
            ColumnLayout {
                anchors.fill:parent;anchors.margins:videoFull?0:16;spacing:12
                RowLayout {
                    visible:!videoFull;spacing:9;Layout.preferredHeight:39
                    LabelText {font.family:bootstrap.name;font.pixelSize:22;color:accent;text:voiceSpace?"\uf413":"\uf249"}
                    LabelText {text:voiceSpace?"Голосовой чат":"Общий чат";font.pixelSize:20;font.bold:true;Layout.fillWidth:true}
                    Action {visible:voiceSpace;text:"В чат";onClicked:backToChat()}
                    Action {visible:voiceSpace;text:expanded?"Показать панели":"Скрыть панели";onClicked:expanded=!expanded}
                    ToolIcon {visible:!voiceSpace;glyph:"\uf52a";active:searching;hint:"Поиск сообщений";onClicked:{searching=!searching;if(searching)searchWords.forceActiveFocus()}}
                }
                RowLayout {
                    visible:searching&&!voiceSpace
                    Field {id:searchWords;placeholderText:"Слова целиком"}
                    Field {id:bySender;placeholderText:"@логин или имя"}

                }
                Rectangle {visible:!videoFull;height:1;Layout.fillWidth:true;color:line}
                Item {
                    id:screenView
                    visible:voiceSpace
                    Layout.fillWidth:true;Layout.fillHeight:true
                    readonly property int n:voicePeople.length
                    readonly property int cols:n===2&&width<height*1.35?1:Math.max(1,Math.ceil(Math.sqrt(n)))
                    readonly property int rows:Math.max(1,Math.ceil(n/cols))
                    readonly property int strip:focused&&n>1&&!videoFull?Math.min(126,height*.24):0
                    readonly property int focusIndex:voicePeople.findIndex(p=>p.id===focused)
                    Timer {id:hideTools;interval:2300}
                    LabelText {anchors.centerIn:parent;visible:screenView.n===0;text:"Здесь пока никого нет";color:dim}
                    Repeater {
                        model:voicePeople
                        delegate:Rectangle {
                            id:tile
                            required property int index
                            required property var modelData
                            readonly property string uid:modelData.id
                            readonly property bool chosen:focused===uid
                            readonly property bool screen:!!modelData.screen&&(!modelData.camera||!showCamera[uid])
                            readonly property bool cam:!!modelData.camera&&!screen
                            readonly property string stream:!voiceSpace?"":screen&&chosen?"V"+uid:cam?"C"+uid:""
                            readonly property int pos:index-(index>screenView.focusIndex?1:0)
                            readonly property int row:Math.floor(index/screenView.cols)
                            readonly property int count:Math.min(screenView.cols,screenView.n-row*screenView.cols)
                            readonly property int gap:8
                            visible:!videoFull||chosen
                            width:chosen?screenView.width:focused?Math.min(screenView.strip*1.78,(screenView.width+gap)/Math.max(1,screenView.n-1)-gap):(screenView.width+gap)/screenView.cols-gap
                            height:chosen?screenView.height-(screenView.strip?screenView.strip+gap:0):focused?screenView.strip:(screenView.height+gap)/screenView.rows-gap
                            x:chosen?0:focused?(screenView.width+gap-(screenView.n-1)*(width+gap))/2+pos*(width+gap):((screenView.cols-count)/2+index%screenView.cols)*(width+gap)
                            y:chosen?0:focused?screenView.height-height:row*(height+gap)
                            color:videoFull?"black":input;radius:videoFull?0:15;clip:true
                            Image {anchors.fill:parent;anchors.margins:4;visible:tile.screen&&!tile.chosen;source:shots["V"+tile.uid]?.blur||"";smooth:true;opacity:0.6}
                            Photo {
                                uid:tile.uid;nick:tile.modelData.name;highlight:false;initialSize:Math.max(11,width*.38)
                                visible:!tile.screen&&!tile.cam;anchors.centerIn:parent
                                width:Math.max(1,Math.min(parent.width*.5,parent.height*.46,112));height:width
                            }
                            VideoOutput {
                                id:picture;anchors.fill:parent;anchors.margins:videoFull?0:4;visible:!!tile.stream
                                fillMode:VideoOutput.PreserveAspectFit
                                function bindVideo(){hub.detachSink(videoSink);clearOutput();if(tile.stream)hub.attach(tile.stream,videoSink)}
                                Component.onCompleted:bindVideo()
                                Connections {target:tile;function onStreamChanged(){Qt.callLater(picture.bindVideo)}}
                            }
                            LabelText {visible:tile.screen&&!tile.chosen;anchors.centerIn:parent;font.family:bootstrap.name;font.pixelSize:28;color:shots["V"+tile.uid]?"white":ink;text:tile.uid===me?"\uf301":"\uf341"}
                            Rectangle {anchors.fill:parent;radius:parent.radius;color:"transparent";border.width:3;border.color:!tile.screen&&speakers.includes(tile.uid)?positive:"transparent"}
                            MouseArea {
                                anchors.fill:parent;hoverEnabled:true;cursorShape:videoFull&&!hideTools.running?Qt.BlankCursor:Qt.PointingHandCursor
                                onPositionChanged:hideTools.restart()
                                onClicked:{if(videoFull)setVideoFull(false);else focused=tile.chosen?"":tile.uid}
                            }
                            ToolIcon {
                                anchors.right:parent.right;anchors.top:parent.top;anchors.margins:7
                                visible:!videoFull&&!!tile.modelData.camera&&!!tile.modelData.screen
                                glyph:tile.screen?"\uf21c":"\uf301";hint:tile.screen?"Камера":"Экран"
                                onClicked:{let copy=Object.assign({},showCamera);copy[tile.uid]=tile.screen;showCamera=copy}
                            }
                            RowLayout {
                                anchors.bottom:parent.bottom;anchors.right:parent.right;anchors.margins:10
                                visible:tile.chosen&&tile.screen&&tile.uid!==me&&(!videoFull||hideTools.running||gain.pressed)
                                Rectangle {
                                    implicitWidth:180;implicitHeight:38;radius:10;color:surface
                                    RowLayout {
                                        anchors.fill:parent;anchors.margins:6
                                        ScreenLevel {id:gain;member:tile.uid}
                                        LabelText {text:Math.round(gain.value)+"%";font.pixelSize:12}
                                    }
                                }
                                ToolIcon {glyph:videoFull?"\uf3de":"\uf3df";hint:videoFull?"Выход · Esc":"На весь экран";onClicked:enlarge("V"+tile.uid)}
                            }
                        }
                    }
                }
                RowLayout {
                    visible:voiceSpace&&expanded&&!videoFull;Layout.alignment:Qt.AlignHCenter
                    ToolIcon {glyph:micOn?"\uf48d":"\uf48e";danger:!micOn;hint:"Микрофон";onClicked:toggleMic()}
                    ToolIcon {glyph:"\uf413";danger:deaf;strike:deaf;hint:"Наушники";onClicked:toggleDeaf()}
                    ToolIcon {glyph:"\uf301";enabled:!screenLocked;active:presenting;hint:"Экран";onClicked:toggleShare()}
                    ToolIcon {glyph:"\uf21c";enabled:!cameraLocked;active:cameraOn;hint:"Камера";onClicked:cameraToggle.clicked()}
                    ToolIcon {glyph:"\uf5bf";danger:true;hint:"Отключиться";onClicked:toggleJoin()}
                }
                ListView {
                    id:messages;visible:!voiceSpace;Layout.fillWidth:true;Layout.fillHeight:true;clip:true;model:historyModel;spacing:0
                    function scrollToLatest(){
                        if(!followEnd.running&&!atYEnd&&moving)return
                        forceLayout();positionViewAtEnd()
                    }
                    onContentHeightChanged:if(followEnd.running)Qt.callLater(scrollToLatest)
                    onHeightChanged:if(followEnd.running)Qt.callLater(scrollToLatest)
                    onMovementStarted:followEnd.stop()
                    LabelText { anchors.centerIn:parent;visible:!historyModel.count;color:dim;text:"Сообщений пока нет" }
                    delegate:RowLayout {
                        id:messageRow
                        readonly property bool isVideo:!!model.fileId&&/\.(mp4|mov|mkv|avi|webm)$/i.test(model.fileName)
                        readonly property bool isMedia:isVideo||isPicture
                        readonly property bool isPicture:!!model.fileId&&/\.(png|jpe?g|bmp|webp|gif)$/i.test(model.fileName)
                        visible:win.matches(model)
                        height:visible?implicitHeight+15:0
                        width:messages.width;spacing:11
                        HoverHandler {id:rowHover}
                        Photo {uid:model.uid;nick:author;Layout.preferredWidth:36;Layout.preferredHeight:36;Layout.alignment:Qt.AlignTop}
                        ColumnLayout {
                            Layout.fillWidth:true;Layout.minimumWidth:0;spacing:3
                            RowLayout {
                                Layout.fillWidth:true;spacing:9
                                LabelText {
                                    text:author;color:win.jumped===model.mid?accent:nickColor(model.uid);font.weight:Font.DemiBold
                                    Layout.maximumWidth:Math.max(60,messageRow.width-205)
                                }
                                LabelText {visible:!!win.jumped&&win.jumped===model.mid;text:"↳";color:accent}
                                LabelText {text:whenText;font.pixelSize:12;color:dim}
                                Item {Layout.fillWidth:true}
                                ToolIcon {
                                    visible:!!model.mid&&!textLocked
                                    opacity:rowHover.hovered||hovered||visualFocus?1:0
                                    implicitHeight:28;size:16;glyph:"\uf51f";hint:"Ответить"
                                    onClicked:{win.replying=model.mid;composer.forceActiveFocus()}
                                }
                                ToolIcon {
                                    id:removeMessage;visible:!!model.mid&&(own||admin)
                                    opacity:rowHover.hovered||hovered||visualFocus?1:0
                                    Behavior on opacity {NumberAnimation {duration:110}}
                                    implicitHeight:28;size:15;danger:true
                                    glyph:"\uf5dd";hint:"Удалить сообщение";onClicked:deleteDialog.ask("deleteMessage",model.mid)
                                }
                            }
                            Rectangle {
                                readonly property var quote:win.original(model.replyId)
                                visible:!!model.replyId;Layout.fillWidth:true;Layout.minimumWidth:0;implicitHeight:36;radius:7;color:tint
                                Rectangle {width:3;height:parent.height;radius:2;color:accent}
                                LabelText {anchors.fill:parent;anchors.leftMargin:10;anchors.rightMargin:8;verticalAlignment:Text.AlignVCenter
                                    text:parent.quote?parent.quote.author+"   "+parent.quote.body:"Сообщение недоступно";color:dim;font.pixelSize:13}
                                MouseArea {anchors.fill:parent;cursorShape:Qt.PointingHandCursor;onClicked:jumpTo(model.replyId)}
                            }
                            TextEdit {
                                id:chatText
                                property bool reveal:false
                                function refreshBadges(){
                                    badges.model=text.indexOf("@")>=0?hub.mentionRects(textDocument):[]
                                }
                                onTextChanged:Qt.callLater(refreshBadges)
                                onWidthChanged:Qt.callLater(refreshBadges)
                                onContentHeightChanged:Qt.callLater(refreshBadges)
                                Repeater {
                                    id:badges
                                    delegate:Rectangle {
                                        required property var modelData
                                        z:-1;radius:6
                                        x:modelData.x-2;y:modelData.y
                                        width:modelData.w+4;height:modelData.h
                                        color:Qt.alpha(modelData.color,0.19)
                                    }
                                }
                                visible:!!model.sourceText;Layout.fillWidth:true;Layout.minimumWidth:0
                                wrapMode:TextEdit.Wrap;readOnly:true;selectByMouse:true;selectByKeyboard:true
                                text:hub.formatChat(model.sourceText,win.chatMembers,win.me,reveal).html
                                textFormat:TextEdit.RichText;color:ink;selectionColor:win.brandColor;selectedTextColor:"white"
                                font.family:"Segoe UI";font.pixelSize:14
                                onLinkActivated:link=>{
                                    if(link==="spoiler:show"){reveal=true;return}
                                    if(!hub.openChatLink(link))notice="Не удалось открыть ссылку"
                                }
                                HoverHandler {id:linkHover;cursorShape:chatText.hoveredLink?Qt.PointingHandCursor:Qt.IBeamCursor}
                                ToolTip.visible:linkHover.hovered&&chatText.hoveredLink.startsWith("http")
                                ToolTip.text:chatText.hoveredLink
                                ToolTip.delay:400
                            }
                            LabelText {visible:model.removed;text:"Вложение удалено";color:dim;font.italic:true}
                            Item {
                                id:mediaCard
                                visible:messageRow.isMedia||!!thumb
                                Layout.preferredWidth:messageRow.isVideo?260:preview.ready?Math.min(260,preview.implicitWidth*180/Math.max(1,preview.implicitHeight)):240
                                Layout.preferredHeight:messageRow.isVideo?146:preview.ready?Math.min(180,preview.implicitHeight*260/Math.max(1,preview.implicitWidth)):84
                                Layout.maximumWidth:Math.max(1,messages.width-50)
                                Image {
                                    id:preview;anchors.fill:parent;asynchronous:true;autoTransform:true
                                    readonly property bool ready:status===Image.Ready
                                    sourceSize:Qt.size(520,360);fillMode:Image.PreserveAspectFit
                                    readonly property string jpeg:model.poster||model.thumb
                                    source:messageRow.isPicture&&model.localUrl?model.localUrl:jpeg?"data:image/jpeg;base64,"+jpeg:""
                                }
                                Rectangle {
                                    visible:!preview.ready;anchors.fill:parent;color:input;radius:12
                                    LabelText {anchors.horizontalCenter:parent.horizontalCenter;y:messageRow.isVideo?parent.height-height-12:(parent.height-height)/2;width:parent.width-24;horizontalAlignment:Text.AlignHCenter;text:fileName;color:dim;elide:Text.ElideMiddle}
                                }
                                Rectangle {
                                    visible:messageRow.isVideo;anchors.centerIn:parent
                                    width:48;height:48;radius:24;color:mediaClick.containsMouse?brandColor:"#b0000000"
                                    LabelText {anchors.centerIn:parent;anchors.horizontalCenterOffset:1;font.family:bootstrap.name;font.pixelSize:29;color:"white";text:"\uf4f4"}
                                }
                                MouseArea {
                                    id:mediaClick;anchors.fill:parent;enabled:messageRow.isMedia;hoverEnabled:true
                                    cursorShape:Qt.PointingHandCursor;acceptedButtons:Qt.LeftButton|Qt.RightButton
                                    onClicked:mouse=>{
                                        if(mouse.button===Qt.RightButton)mediaMenu.at(fileId,mapToItem(Overlay.overlay,mouse.x,mouse.y))
                                        else mediaAction(fileId,false)
                                    }
                                }
                            }
                            Action {
                                visible:!messageRow.isMedia&&!!fileId;enabled:!movingFile;Layout.maximumWidth:messages.width-48
                                text:"Скачать  ·  "+fileName+"  ·  "+(fileBytes/1048576).toFixed(2)+" МБ"
                                onClicked:hub.getFile(fileId,fileName,fileBytes)
                            }
                        }
                    }
                }
                RowLayout {
                    visible:movingFile&&!voiceSpace
                    LabelText {text:transferStatus;Layout.fillWidth:true}
                    Action {text:"Отмена";onClicked:{pendingMedia="";hub.cancelFile()}}
                }
                ListView {
                    visible:count>0&&!voiceSpace;Layout.fillWidth:true;spacing:6;Layout.preferredHeight:Math.min(count,4)*48-6;clip:true
                    model:composer.query==="!"?[]:people.concat(offlineNames).filter(p=>p.id&&p.id!==me&&(p.id.startsWith(composer.query.toLowerCase())||p.name.toLowerCase().startsWith(composer.query.toLowerCase())))
                    delegate:Action {
                        width:ListView.view.width;implicitHeight:42;leftPadding:12;rightPadding:12;topPadding:7;bottomPadding:7
                        contentItem:RowLayout {
                            spacing:10
                            Photo {uid:modelData.id;nick:modelData.name;Layout.preferredWidth:24;Layout.preferredHeight:24}
                            LabelText {text:modelData.name;font.weight:Font.DemiBold;Layout.maximumWidth:messages.width*0.48}
                            LabelText {text:"@"+modelData.id;color:dim;Layout.fillWidth:true}
                        }
                        onClicked:{composer.text=composer.text.slice(0,composer.text.lastIndexOf("@"))+"@"+modelData.id+" ";composer.forceActiveFocus();composer.cursorPosition=composer.length}}
                }
                LabelText {
                    visible:!voiceSpace&&!!typingLine;text:typingLine;color:accent
                    Layout.fillWidth:true;Layout.leftMargin:4;font.pixelSize:13;font.weight:Font.DemiBold
                }
                RowLayout {
                    visible:!voiceSpace&&!!replying;Layout.fillWidth:true;spacing:8
                    readonly property var quote:win.original(replying)
                    LabelText {text:parent.quote?"Ответ для "+parent.quote.author+"   "+parent.quote.body:"Сообщение недоступно"
                        Layout.fillWidth:true;Layout.minimumWidth:0;color:accent;font.pixelSize:13}
                    ToolIcon {glyph:"\uf659";hint:"Отменить ответ";implicitHeight:27;size:15;onClicked:replying=""}
                }
                RowLayout {
                    visible:!voiceSpace;spacing:8
                    ToolIcon {glyph:"\uf4b3";implicitHeight:46;size:26;reinforced:true;enabled:!movingFile&&!textLocked;hint:"Вложить файл до "+attachmentLimit+" МБ";onClicked:hub.sendFile()}
                    ScrollView {
                        Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredHeight:Math.max(46,Math.min(136,composer.contentHeight+24))
                        clip:true;ScrollBar.horizontal.policy:ScrollBar.AlwaysOff
                        TextArea { id:composer;enabled:!textLocked;placeholderText:textLocked?"Отправка ограничена · "+restrictionText(restriction(me,"text")):"Сообщение"
                        wrapMode:TextEdit.Wrap;selectByMouse:true;font.pixelSize:15
                        color:ink;selectionColor:win.brandColor;placeholderTextColor:dim
                        padding:12;leftPadding:14
                        background:Rectangle {radius:10;color:win.input;border.color:composer.activeFocus?accent:line}
                        onPressed: { forceActiveFocus() }
                        function decorate(mark){
                            const start=selectionStart,end=selectionEnd
                            insert(end,mark);insert(start,mark)
                            select(start+mark.length,end+mark.length)
                        }
                        Keys.priority:Keys.BeforeItem
                        Keys.onPressed:event=>{
                            if(event.modifiers===Qt.ControlModifier){
                                const mark=event.key===Qt.Key_B?"**":event.key===Qt.Key_I?"__":event.key===Qt.Key_U?"++":""
                                if(mark){event.accepted=true;decorate(mark);return}
                            }
                            if((event.key===Qt.Key_Return||event.key===Qt.Key_Enter)&&!(event.modifiers&Qt.ShiftModifier)&&!inputMethodComposing){
                                event.accepted=true
                                if(!event.isAutoRepeat)submit()
                            }else if(event.key===Qt.Key_Escape&&replying){replying="";event.accepted=true}
                            else if(event.matches(StandardKey.Paste)){
                                event.accepted=true
                                if(!event.isAutoRepeat&&!hub.pasteAttachment())composer.paste()
                            }
                        }
                        readonly property string query:(/(?:^|\s)@([^\s@]*)$/.exec(text)||[])[1]??"!"
                        property bool typing:false
                        function stopTyping(){
                            pauseTyping.stop();refreshTyping.stop()
                            if(typing&&connected)hub.send({op:"typing",value:false})
                            typing=false
                        }
                        Timer {id:pauseTyping;interval:2400;onTriggered:composer.stopTyping()}
                        Timer {id:refreshTyping;interval:1700;repeat:true;onTriggered:hub.send({op:"typing",value:true})}
                        onTextChanged:{
                            if(!connected||!text.trim()){stopTyping();return}
                            if(!typing){typing=true;hub.send({op:"typing",value:true});refreshTyping.start()}
                            pauseTyping.restart()
                        }
                        onActiveFocusChanged:if(!activeFocus)stopTyping()
                        function submit(){
                            if(!text.trim()||textLocked)return
                            if(Array.from(text.trim()).length>2000){notice="В сообщении больше 2000 символов";return}
                            stopTyping();hub.send({op:"chat",text:text,reply:replying});replying=""
                            searching=false;clear();forceActiveFocus();scrollDown()
                        }
                        }
                    }
                    ToolIcon {glyph:"\uf6b9";size:21;hint:"Отправить";enabled:!textLocked;active:true;implicitHeight:46;onClicked:composer.submit() }
                }
            }
        }
        Rectangle {
            visible:!expanded;Layout.preferredWidth:Math.min(282,win.width*.238);Layout.fillHeight:true;color:surface;radius:16
            ColumnLayout {
                anchors.fill:parent;anchors.margins:16;spacing:12
                RowLayout {
                    Layout.preferredHeight:39;Layout.fillWidth:true;spacing:9
                    LabelText {font.family:bootstrap.name;font.pixelSize:21;text:"\uf4cf";color:accent}
                    LabelText {text:"Участники";font.bold:true;font.pixelSize:20;Layout.fillWidth:true}
                    LabelText {text:String(people.length+offlineNames.length);color:dim}
                }
                Rectangle {height:1;Layout.fillWidth:true;color:line}
                ListView {
                    id:roster;Layout.fillWidth:true;Layout.fillHeight:true;clip:true;spacing:9
                    ScrollBar.vertical:ScrollBar {}
                    model:[{section:"ОНЛАЙН",count:people.length}].concat(people,
                        [{section:"НЕ В СЕТИ",count:offlineNames.length}],
                        offlineNames)
                    delegate:Item {
                        width:roster.width;height:modelData.section?31:40
                        property var member:modelData
                        LabelText {
                            anchors.verticalCenter:parent.verticalCenter;visible:!!parent.member.section
                            text:(parent.member.section||"")+"   |   "+(parent.member.count||0)
                            color:dim;font.pixelSize:12;font.weight:Font.DemiBold
                        }
                        RowLayout {
                            anchors.fill:parent;visible:!parent.member.section;spacing:10
                            Rectangle {
                                width:36;height:36;radius:12;color:modelData.away?win.hover:tint
                                Photo {anchors.fill:parent;uid:modelData.id||"";nick:modelData.name||""}
                                Rectangle { width:13;height:13;radius:7;anchors.bottom:parent.bottom;anchors.right:parent.right;border.width:2;border.color:surface;color:modelData.away?dim:positive }
                            }
                            ColumnLayout {
                                Layout.fillWidth:true;spacing:0
                                RowLayout {
                                    Layout.fillWidth:true;spacing:4
                                    LabelText {text:modelData.name||"";Layout.maximumWidth:Math.max(55,roster.width-86-(modelData.creator?22:0)-(modelData.id===me?24:0));font.weight:Font.DemiBold;color:modelData.away?dim:ink}
                                    Crown {visible:!!modelData.creator}
                                    LabelText {visible:modelData.id===me;text:"вы";color:dim;font.pixelSize:12}
                                    Item {Layout.fillWidth:true}
                                }
                                LabelText {visible:!!modelData.admin||bans.includes(modelData.id);Layout.fillWidth:true;text:modelData.creator?"Создатель":bans.includes(modelData.id)?"Заблокирован":"Администратор";color:dim;font.pixelSize:12}
                            }
                            LabelText {visible:!!modelData.voice;font.family:bootstrap.name;text:"\uf48d";font.pixelSize:17;color:positive}
                        }
                        MemberClick {who:modelData}
                    }
                }
            }
        }
    }
    component MemberClick: MouseArea {
        required property var who
        anchors.fill:parent;acceptedButtons:Qt.RightButton
        enabled:!!who.id&&who.id!==me
        onClicked:mouse=>{
            const pos=mapToItem(Overlay.overlay,mouse.x,mouse.y)
            memberMenu.targetId=who.id
            memberMenu.x=Math.max(8,Math.min(pos.x,win.width-memberMenu.width-8))
            memberMenu.y=Math.max(8,Math.min(pos.y,win.height-memberMenu.implicitHeight-8))
            memberMenu.open()
        }
    }
    Popup {
        id:memberMenu;parent:Overlay.overlay;width:288;padding:12;modal:true
        property string targetId:""
        readonly property var who:people.concat(offlineNames).find(p=>p.id===targetId)||({})
        readonly property bool blocked:bans.includes(targetId)
        readonly property bool manage:admin&&!who.creator&&(creator||!who.admin)
        function act(op,value=false){
            close()
            if(admin&&who.id&&who.id!==me&&!who.creator)hub.send({op:op,target:targetId,value:value})
        }
        background:Rectangle {color:surface;radius:15;border.color:line}
        contentItem:ColumnLayout {
            spacing:7
            LabelText {text:memberMenu.who.name||memberMenu.targetId;Layout.fillWidth:true;font.bold:true;color:nickColor(memberMenu.targetId)}
            LabelText {text:"Регистрация   ·   "+memberDate(memberMenu.who.created);color:dim;font.pixelSize:13}
            LabelText {text:memberMenu.who.away?"Был в сети   ·   "+memberDate(memberMenu.who.lastSeen,true):"Сейчас в сети";color:memberMenu.who.away?dim:positive;font.pixelSize:13}
            Action {
                Layout.fillWidth:true
                text:win.localMuted(memberMenu.targetId)?"Включить звук для меня":"Отключить звук для меня"
                onClicked:{hub.muteUser(memberMenu.targetId,!win.localMuted(memberMenu.targetId));muteRevision++;memberMenu.close()}
            }
            Action {visible:memberMenu.manage&&!memberMenu.blocked;Layout.fillWidth:true;text:"Ограничения";onClicked:{limitDialog.uid=memberMenu.targetId;memberMenu.close();moderationInfo="";limitDialog.open()}}
            Action {visible:memberMenu.manage&&!memberMenu.who.admin;Layout.fillWidth:true;text:"Удалить аккаунт";danger:true;onClicked:{deleteDialog.ask("deleteAccount",memberMenu.targetId);memberMenu.close()}}
            Action {visible:memberMenu.manage&&!memberMenu.who.away&&!memberMenu.blocked;Layout.fillWidth:true;text:"Отключить от сервера";onClicked:memberMenu.act("kick")}
            Action {visible:memberMenu.manage;Layout.fillWidth:true;danger:!memberMenu.blocked
                text:memberMenu.blocked?"Разблокировать":"Заблокировать"
                onClicked:memberMenu.act(memberMenu.blocked?"unban":"ban")}
        }
    }
    Popup {
        id:limitDialog;modal:true;width:510;anchors.centerIn:Overlay.overlay;padding:22
        property string uid:""
        background:Rectangle {color:surface;radius:18;border.color:line}
        contentItem:ColumnLayout {
            spacing:13
            LabelText {text:"Ограничения · @"+limitDialog.uid;font.pixelSize:20;font.bold:true;Layout.fillWidth:true}
            RowLayout {
                LabelText {text:"Срок";color:dim}
                Picker {id:limitDuration;Layout.fillWidth:true;model:["5 минут","1 час","24 часа","7 дней","30 дней","Бессрочно"]}
            }
            Repeater {
                model:features
                delegate:RowLayout {
                    required property int index
                    required property string modelData
                    readonly property double until:restriction(limitDialog.uid,modelData)
                    Layout.fillWidth:true
                    ColumnLayout {
                        Layout.fillWidth:true;Layout.preferredWidth:226;spacing:2
                        LabelText {text:featureNames[index];font.bold:true}
                        LabelText {text:restrictionText(until);font.pixelSize:13;color:until?negative:dim}
                    }
                    Item {Layout.fillWidth:true}
                    Action {visible:!!until;text:"Снять";onClicked:hub.send({op:"limit",target:limitDialog.uid,feature:modelData,seconds:0})}
                    Action {text:until?"Изменить":"Ограничить";onClicked:hub.send({op:"limit",target:limitDialog.uid,feature:modelData,seconds:[300,3600,86400,604800,2592000,-1][limitDuration.currentIndex]})}
                }
            }
            LabelText {visible:!!moderationInfo;text:moderationInfo;Layout.fillWidth:true;color:accent}
            Action {text:"Готово";main:true;Layout.alignment:Qt.AlignRight;onClicked:limitDialog.close()}
        }
    }
    Popup {
        id:deleteDialog;modal:true;anchors.centerIn:Overlay.overlay;width:442;padding:22
        property string operation:""
        property string key:""
        property string problem:""
        function ask(op,k){operation=op;key=k;problem="";verifyDelete.clear();open()}
        onClosed:verifyDelete.clear()
        background:Rectangle {color:surface;radius:18;border.color:line}
        contentItem:ColumnLayout {
            spacing:14
            LabelText {text:deleteDialog.operation==="deleteMessage"?"Удалить сообщение?":"Удалить аккаунт @"+deleteDialog.key+"?";font.pixelSize:19;font.bold:true;Layout.fillWidth:true;wrapMode:Text.Wrap}
            LabelText {Layout.fillWidth:true;wrapMode:Text.Wrap;color:dim;text:deleteDialog.operation==="deleteMessage"?"Сообщение и вложение исчезнут у всех участников.":"Профиль, аватар, сообщения и вложения на этом сервере будут удалены без возможности восстановления."}
            Field {id:verifyDelete;visible:deleteDialog.operation!=="deleteMessage"
                placeholderText:deleteDialog.operation==="deleteSelf"?"Текущий пароль":"Введите логин для подтверждения"
                echoMode:deleteDialog.operation==="deleteSelf"?TextInput.Password:TextInput.Normal}
            LabelText {visible:!!deleteDialog.problem;Layout.fillWidth:true;color:negative;text:deleteDialog.problem}
            RowLayout {
                Action {text:"Отмена";onClicked:deleteDialog.close()}
                Item {Layout.fillWidth:true}
                Action {text:"Удалить";danger:true
                    enabled:deleteDialog.operation==="deleteMessage"||(deleteDialog.operation==="deleteSelf"?verifyDelete.text.length>=8:verifyDelete.text===deleteDialog.key)
                    onClicked:{
                        if(deleteDialog.operation==="deleteSelf"){
                            hub.send({op:"deleteSelf",password:verifyDelete.text});verifyDelete.clear()
                        }else{
                            hub.send({op:deleteDialog.operation,target:deleteDialog.key});deleteDialog.close()
                        }
                    }
                }
            }
        }
    }
    Popup {
        id:pasteDialog;anchors.centerIn:Overlay.overlay;modal:true;width:440;padding:20
        property var names:[]
        property string preview:""
        onClosed:{hub.resolvePaste(false);names=[];preview="";composer.forceActiveFocus()}
        background:Rectangle {radius:18;color:surface;border.color:line}
        contentItem:ColumnLayout {
            spacing:13
            LabelText {text:"Вложение в общий чат";font.bold:true;font.pixelSize:20}
            Image {source:pasteDialog.preview;visible:!!source.toString();Layout.alignment:Qt.AlignHCenter;fillMode:Image.PreserveAspectFit;Layout.maximumHeight:180;Layout.maximumWidth:260;Layout.preferredWidth:260}
            ListView {
                Layout.fillWidth:true;Layout.preferredHeight:Math.min(count,6)*28;clip:true;model:pasteDialog.names
                ScrollBar.vertical:ScrollBar {}
                delegate:LabelText {width:ListView.view.width-14;height:28;text:modelData;elide:Text.ElideMiddle}
            }
            RowLayout {
                Action {text:"Отмена";onClicked:pasteDialog.close()}
                Item {Layout.fillWidth:true}
                Action {main:true;text:"Отправить"+(pasteDialog.names.length>1?" ("+pasteDialog.names.length+")":"")
                    onClicked:{hub.resolvePaste(true);pasteDialog.close()}}
            }
        }
    }
    Popup {
        id:viewer;property bool movie:false;modal:true;anchors.centerIn:Overlay.overlay;width:win.width-100;height:win.height-100;padding:14
        background:Rectangle {color:surface;radius:18}
        onClosed:{player.stop();player.source="";photoView.source=""}
        contentItem:ColumnLayout {
            Item {
                Layout.fillWidth:true;Layout.fillHeight:true
                Image {id:photoView;visible:!viewer.movie;anchors.fill:parent;fillMode:Image.PreserveAspectFit;asynchronous:true;sourceSize:Qt.size(2560,1440)}
                VideoOutput {id:movieView;visible:viewer.movie;anchors.fill:parent}
                MediaPlayer {id:player;onErrorOccurred:(error,description)=>{if(viewer.visible&&viewer.movie){viewer.close();notice="Не удалось воспроизвести видео"}};videoOutput:movieView;audioOutput:AudioOutput {volume:master.value/100}}
            }
            RowLayout {
                Action {visible:viewer.movie;text:player.playing?"Пауза":"Воспроизвести";onClicked:player.playing?player.pause():player.play()}
                Level {visible:viewer.movie;Layout.fillWidth:true;to:Math.max(1,player.duration);value:player.position;onMoved:player.position=value}
                Item {Layout.fillWidth:!viewer.movie}
                Action {text:"Закрыть";onClicked:viewer.close()}
            }
        }
    }
    Popup {
        id:adminPanel
        width:win.width;height:win.height
        property int section:0
        readonly property int page:room?section:0
        onSelectedIdChanged:{section=0;marked=[];logRows=[]}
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
        function sortedFiles(storage,order,duplicates){
            let rows=(storage?.files||[]).slice()
            if(duplicates){
                const counts={}
                for(const row of rows)if(row.digest)counts[row.digest]=(counts[row.digest]||0)+1
                rows=rows.filter(row=>counts[row.digest]>1)
            }
            return rows.sort((a,b)=>order===0?b.time-a.time:order===1?b.size-a.size:a.id.localeCompare(b.id))
        }
        anchors.centerIn:Overlay.overlay;modal:true;padding:16;focus:true
        closePolicy:Popup.NoAutoClose
        property bool linked:false
        property bool waiting:false
        property var rooms:[]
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
        function chooseBrand(kind){
            const result=hub.selectImage(kind==="banner")
            if(result.error){message=result.error;return}
            if(result.data)send("appearance",{target:kind,text:result.data})
        }
        function ask(op,uid=""){
            action=op;target=uid;confirmText.clear();confirmAdmin.open()
        }
        onClosed:{controlApi.logout();adminPassword.clear();createSecret.clear();confirmAdmin.close()}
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
                adminPanel.rooms=[];adminPanel.selectedId="";createSecret.clear();confirmAdmin.close()
            }
            function onCatalog(result){
                const first=!adminPanel.linked
                adminPanel.linked=true;adminPanel.waiting=false;adminPanel.rooms=result.rooms;adminPanel.marked=[]
                adminPanel.selectedId=result.id;adminPanel.message=result.text
                if(first&&result.rooms.length){
                    adminPanel.selectedId=result.rooms[0].id;adminPanel.send("list");return
                }
                const s=adminPanel.room
                roomName.text=s?s.name:""
                const media=s?.video
                videoHeight.text=String(media?.Height||1440);videoFPS.text=String(media?.FPS||60);videoMbps.text=String(Math.min(20,media?.Mbps||20));idleMinutes.text=String(media?.Idle||0)
                const l=s?.storage?.limits
                maxMB.text=String(l?.MaxMB||100);quotaMB.text=String(l?.QuotaMB||2048)
                keepDays.text=String(l?.Days||7);keepDepth.text=String(l?.Depth||150)
                registrationPicker.currentIndex=s?modeKeys.indexOf(s.mode):2
                createSecret.clear()
            }
        }
        background:Rectangle {color:win.color}
        contentItem:RowLayout {
            spacing:14
            Rectangle {
                Layout.preferredWidth:252;Layout.fillHeight:true;color:surface;radius:18
                ColumnLayout {
                    anchors.fill:parent;anchors.margins:12;spacing:8
                    Rectangle {
                        Layout.fillWidth:true;implicitHeight:90;radius:14;color:tint
                        Rectangle {width:parent.height;height:width;anchors.right:parent.right;radius:width/2;color:accent;opacity:0.11}
                        Image {source:"qrc:/remote.png";anchors.left:parent.left;anchors.leftMargin:14;y:9;width:42;height:42;mipmap:true}
                        LabelText {text:"Remote Admin";x:14;y:56;font.bold:true;font.pixelSize:21}
                    }
                    LabelText {text:adminPanel.linked?apiAddress.text:"Управление API";color:dim;Layout.fillWidth:true;elide:Text.ElideRight}
                    Repeater {
                        model:adminPanel.linked&&adminPanel.room?["Обзор","Оформление","Участники","Хранилище","Голос и видео","Мониторинг","Журнал"]:[]
                        Action {text:modelData;implicitHeight:32;Layout.fillWidth:true;main:adminPanel.page===index;onClicked:adminPanel.section=index}
                    }
                    Rectangle {Layout.fillWidth:true;height:1;color:line;visible:adminPanel.linked}
                    ColumnLayout {
                        visible:adminPanel.linked;Layout.fillWidth:true;Layout.fillHeight:true;spacing:4;enabled:!adminPanel.waiting
                    LabelText {text:"Серверы  ·  "+adminPanel.rooms.length;font.pixelSize:17;font.bold:true}
                    Action {text:"+   Создать сервер";implicitHeight:31;Layout.fillWidth:true;main:!adminPanel.room;onClicked:{
                        adminPanel.selectedId="";roomName.clear();registrationPicker.currentIndex=2;createSecret.clear();adminPanel.message=""
                    }}
                    ListView {
                        Layout.fillWidth:true;Layout.fillHeight:true;clip:true;spacing:6;model:adminPanel.rooms
                        delegate:Rectangle {
                            width:ListView.view.width;height:51;radius:12;color:modelData.id===adminPanel.selectedId?tint:input
                            border.color:modelData.id===adminPanel.selectedId?accent:line
                            Column {
                                x:14;anchors.verticalCenter:parent.verticalCenter;spacing:4;width:parent.width-28
                                LabelText {text:modelData.name;width:parent.width;font.bold:true}
                                LabelText {text:modelData.online+" онлайн · всего "+modelData.users;color:dim;font.pixelSize:12}
                            }
                            MouseArea {anchors.fill:parent;onClicked:{adminPanel.selectedId=modelData.id;adminPanel.send("list")}}
                        }
                    }
                    Action {text:"Обновить список";implicitHeight:30;Layout.fillWidth:true;onClicked:adminPanel.send("list")}

                    }
                    Item {visible:!adminPanel.linked;Layout.fillHeight:true}
                    Action {text:connected?"Вернуться в чат":"Мои серверы";Layout.fillWidth:true;onClicked:adminPanel.close()}
                }
            }
            Rectangle {
                Layout.fillWidth:true;Layout.fillHeight:true;color:surface;radius:18
                ColumnLayout {
                    anchors.fill:parent;anchors.margins:24;spacing:16
            Item {
                visible:!adminPanel.linked;Layout.fillWidth:true;Layout.fillHeight:true
                ColumnLayout {
                    anchors.centerIn:parent;width:400;spacing:12;enabled:!adminPanel.waiting
                    LabelText {text:"Вход создателя API";font.pixelSize:20;font.bold:true}
                    LabelText {text:"Подключение не прервёт текущий звонок.";color:dim}
                    Field {id:apiAddress;placeholderText:"Домен или IP:порт API";onTextEdited:{apiTls.clear();adminPassword.clear()}}
                    Field {id:apiTls;visible:/^[0-9.]+(:[0-9]+)?$/.test(apiAddress.text)||apiAddress.text.startsWith("[");placeholderText:"Имя TLS для IP"}
                    Field {id:adminLogin;placeholderText:"Логин создателя";maximumLength:32}
                    Field {id:adminPassword;placeholderText:"Пароль Remote Admin";echoMode:TextInput.Password;onAccepted:connectAdmin.clicked()}
                    Action {
                        id:connectAdmin;main:true;Layout.fillWidth:true;text:adminPanel.waiting?"Подключение…":"Подключиться"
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
                    RowLayout {LabelText {text:"Регистрация";color:dim} Picker {id:registrationPicker;model:modeNames;currentIndex:2;Layout.fillWidth:true}}
                    Field {visible:!adminPanel.room;id:createSecret;echoMode:TextInput.Password;placeholderText:"Пароль профиля создателя на этом сервере"}
                    LabelText {visible:!adminPanel.room;text:"Для входа в комнату используйте логин создателя API и этот отдельный пароль.";wrapMode:Text.Wrap;Layout.fillWidth:true;color:dim}
                    RowLayout {
                        Action {text:adminPanel.room?"Сохранить":"Создать";main:true
                            enabled:!!roomName.text.trim()&&(!!adminPanel.room||createSecret.text.length>=8)
                            onClicked:adminPanel.send(adminPanel.room?"configure":"create",{name:roomName.text,mode:modeKeys[registrationPicker.currentIndex],password:createSecret.text})}
                        Item {Layout.fillWidth:true}
                        Action {visible:!!adminPanel.room;text:"Удалить сервер";danger:true;onClicked:adminPanel.ask("remove")}
                    }
                    }
                    RowLayout {
                        visible:adminPanel.page===1;Layout.fillWidth:true;spacing:10
                        ServerHeader {
                            Layout.preferredWidth:210;Layout.preferredHeight:88
                            title:adminPanel.room?.name||""
                            logo:adminPanel.room?.icon?hub.roundAvatar(adminPanel.room.icon):""
                            banner:adminPanel.room?.banner||""
                        }
                        ColumnLayout {
                            RowLayout {
                                Action {text:"Выбрать аватар";onClicked:adminPanel.chooseBrand("icon")}
                                Action {visible:!!adminPanel.room?.icon;text:"Убрать";onClicked:adminPanel.send("appearance",{target:"icon",text:""})}
                            }
                            RowLayout {
                                Action {text:"Выбрать баннер";onClicked:adminPanel.chooseBrand("banner")}
                                Action {visible:!!adminPanel.room?.banner;text:"Убрать";onClicked:adminPanel.send("appearance",{target:"banner",text:""})}
                            }
                        }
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
                                LabelText {text:"@"+modelData.id+(modelData.creator?" · Создатель":modelData.banned?" · Бан":modelData.admin?" · Администратор":"");font.pixelSize:12;Layout.fillWidth:true;color:dim}
                            }
                            Action {visible:!modelData.creator&&!modelData.banned;text:modelData.admin?"Снять права":"Назначить админом"
                                onClicked:adminPanel.send("setAdmin",{target:modelData.id,value:!modelData.admin})}
                            Action {text:"Сменить пароль";onClicked:adminPanel.ask("reset",modelData.id)}
                        }
                    }
                    RowLayout {
                        visible:!!adminPanel.room&&adminPanel.page===0
                        Action {text:"Завершить показы";onClicked:adminPanel.send("stop")}
                        Action {text:"Очистить чат";danger:true;onClicked:adminPanel.ask("clear")}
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
                            Action {main:true;text:"Применить";enabled:maxMB.acceptableInput&&quotaMB.acceptableInput&&keepDays.acceptableInput&&keepDepth.acceptableInput&&Number(maxMB.text)<=Number(quotaMB.text)
                                onClicked:{
                                    adminPanel.proposed={MaxMB:Number(maxMB.text),QuotaMB:Number(quotaMB.text),Days:Number(keepDays.text),Depth:Number(keepDepth.text)}
                                    adminPanel.ask("storage")
                                }}
                            Picker {id:sortFiles;model:["По дате","По размеру","По автору"];Layout.fillWidth:true;currentIndex:0}
                            RemoteCheck {id:dupes;text:"Дубликаты";onToggled:adminPanel.marked=[];palette.windowText:ink}
                        }
                        ListView {
                            id:inventory;Layout.fillWidth:true;Layout.fillHeight:true;clip:true;spacing:5
                            model:adminPanel.sortedFiles(adminPanel.room?.storage,sortFiles.currentIndex,dupes.checked)
                            LabelText {anchors.centerIn:parent;visible:inventory.count===0;color:dim;text:"Список пуст"}
                            delegate:Rectangle {
                                width:inventory.width;height:56;radius:10;color:adminPanel.marked.includes(modelData.file)?tint:input
                                Column {
                                    x:12;y:6;spacing:2;width:parent.width-24
                                    LabelText {width:parent.width;text:modelData.filename+"   ·   "+(modelData.size/1048576).toFixed(2)+" МБ"}
                                    LabelText {width:parent.width;text:"@"+modelData.id+"   ·   "+Qt.formatDateTime(new Date(modelData.time),"dd.MM.yyyy hh:mm")+(dupes.checked?"   ·   "+modelData.digest.slice(0,12):"");color:dim;font.pixelSize:12}
                                }
                                MouseArea {anchors.fill:parent;onClicked:{
                                    const id=modelData.file, list=adminPanel.marked
                                    adminPanel.marked=list.includes(id)?list.filter(x=>x!==id):list.concat([id])
                                }}
                            }
                        }
                        RowLayout {
                            Action {text:"Выбрать все";onClicked:adminPanel.marked=inventory.model.map(x=>x.file)}
                            Action {text:"Снять выбор";onClicked:adminPanel.marked=[]}
                            Action {text:"Удалить ("+adminPanel.marked.length+")";danger:true;enabled:adminPanel.marked.length>0;onClicked:adminPanel.ask("eraseFiles")}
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
                        LabelText {text:"0 отключает таймер. Учитываются голос, трансляции и сообщения.";wrapMode:Text.Wrap;color:dim;Layout.fillWidth:true}
                        Action {text:"Сохранить";main:true;enabled:videoHeight.acceptableInput&&videoFPS.acceptableInput&&videoMbps.acceptableInput&&idleMinutes.acceptableInput
                            onClicked:adminPanel.send("videoLimits",{video:{Height:Number(videoHeight.text),FPS:Number(videoFPS.text),Mbps:Number(videoMbps.text),Idle:Number(idleMinutes.text)}})}
                        Item {Layout.fillHeight:true}
                    }
                    ColumnLayout {
                        visible:adminPanel.page===5;Layout.fillWidth:true;Layout.fillHeight:true;spacing:12
                        LabelText {text:"Весь сервер   ·   API "+adminPanel.apiRelease+"   ·   "+(adminPanel.stats.time?Qt.formatTime(new Date(adminPanel.stats.time),"hh:mm:ss"):"Сбор данных…");color:dim}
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
                                        LabelText {text:modelData[0];color:dim;Layout.fillWidth:true}
                                        LabelText {text:modelData[1];font.pixelSize:19;font.bold:true;Layout.fillWidth:true}
                                    }
                                }
                            }
                        }
                        LabelText {text:"Температура";font.bold:true}
                        ListView {
                            Layout.fillHeight:true;Layout.fillWidth:true;clip:true;model:adminPanel.stats.sensors||[]
                            LabelText {visible:!parent.count;text:"Нет доступных датчиков";color:dim}
                            delegate:LabelText {width:ListView.view.width;height:26;text:(modelData.label||"Датчик")+"   ·   "+modelData.value.toFixed(1)+" °C";color:accent}
                        }
                    }
                    ColumnLayout {
                        visible:adminPanel.page===6;Layout.fillWidth:true;Layout.fillHeight:true;spacing:12
                        RowLayout {
                            Field {id:logFilter;maximumLength:64;placeholderText:"Логин, действие или результат";onAccepted:adminPanel.queryLogs(false)}
                            Picker {id:kindPicker;model:["Все типы","Система","Remote Admin","Участники","Ошибки"];currentIndex:0;Layout.preferredWidth:145;onActivated:adminPanel.queryLogs(false)}
                            RemoteCheck {id:allRooms;text:"Весь API";onClicked:adminPanel.queryLogs(false)}
                            Action {text:"Найти";onClicked:adminPanel.queryLogs(false)}
                        }
                        LabelText {text:"Показано событий: "+adminPanel.logRows.length+"   ·   до 300 последних совпадений";color:dim}
                        ListView {
                            Layout.fillHeight:true;Layout.fillWidth:true;clip:true;spacing:5;model:adminPanel.logRows
                            LabelText {visible:!parent.count;anchors.centerIn:parent;text:"Нет событий по фильтру";color:dim}
                            delegate:Rectangle {
                                width:ListView.view.width;height:61;radius:11;color:input
                                Column {
                                    x:12;y:8;width:parent.width-24;spacing:4
                                    LabelText {width:parent.width;font.pixelSize:12;color:modelData.Kind==="error"?negative:dim
                                        text:Qt.formatDateTime(new Date(modelData.Time),"dd.MM.yyyy hh:mm:ss")+"   ·   "+modelData.Kind+"   ·   "+(adminPanel.rooms.find(s=>s.id===modelData.Room)?.name||modelData.Room||"API")}
                                    LabelText {width:parent.width;text:(modelData.Actor?"@"+modelData.Actor+"    ":"")+modelData.Action+"   ·   "+modelData.Result}
                                }
                            }
                        }
                        LabelText {text:"Ротация журналов всего API";font.bold:true}
                        LabelText {text:"Каждые сутки или по размеру. При снижении лимитов старые архивы удаляются.";Layout.fillWidth:true;color:dim;wrapMode:Text.Wrap}
                        GridLayout {
                            Layout.fillWidth:true;columns:4
                            LabelText {text:"Файл, 1–64 МБ"}
                            LabelText {text:"Дней, 1–365"}
                            LabelText {text:"Архивов, 1–20"}
                            Item {width:1}
                            Field {id:logMB;validator:IntValidator {bottom:1;top:64}}
                            Field {id:logDays;validator:IntValidator {bottom:1;top:365}}
                            Field {id:logCount;validator:IntValidator {bottom:1;top:20}}
                            Action {text:"Применить";main:true;enabled:logMB.acceptableInput&&logDays.acceptableInput&&logCount.acceptableInput;onClicked:adminPanel.queryLogs(true)}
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
            background:Rectangle {radius:16;color:surface;border.color:line}
            contentItem:ColumnLayout {
                spacing:14
                LabelText {text:adminPanel.action==="reset"?"Новый пароль профиля @"+adminPanel.target:
                    adminPanel.action==="storage"?"Применить лимиты? Старые сообщения сверх глубины истории и просроченные вложения будут удалены сразу.":
                    adminPanel.action==="eraseFiles"?"Удалить выбранные вложения ("+adminPanel.marked.length+")? Текст сообщений останется.":
                    adminPanel.action==="clear"?"Удалить сообщения и вложения?":"Удалить сервер вместе с участниками, историей и файлами?";font.bold:true;Layout.fillWidth:true;wrapMode:Text.Wrap}
                LabelText {visible:adminPanel.action==="remove";text:"Для подтверждения введите «"+(adminPanel.room?.name||"")+"»";Layout.fillWidth:true;wrapMode:Text.Wrap;color:dim}
                Field {id:confirmText;visible:["reset","remove"].includes(adminPanel.action);echoMode:adminPanel.action==="reset"?TextInput.Password:TextInput.Normal}
                RowLayout {
                    Action {text:"Отмена";onClicked:confirmAdmin.close()}
                    Item {Layout.fillWidth:true}
                    Action {text:"Подтвердить";danger:true;enabled:!confirmText.visible||(adminPanel.action==="remove"?confirmText.text===adminPanel.room?.name:confirmText.text.length>=8)
                        onClicked:{adminPanel.send(adminPanel.action,adminPanel.action==="storage"?{storage:adminPanel.proposed}:adminPanel.action==="eraseFiles"?{files:adminPanel.marked}:adminPanel.action==="reset"?{target:adminPanel.target,password:confirmText.text}:{name:confirmText.text});confirmAdmin.close()}}
                }
            }
        }
    }
    Popup {
        id:soundDialog;anchors.centerIn:Overlay.overlay;modal:true;width:770;height:Math.min(win.height-28,670);padding:20
        property string tab:"Звук"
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
        onClosed:{captureKey=-1;staffPassword.clear();oldPassword.clear();newPassword.clear()}
        onAboutToShow:{if(!connected&&["Аккаунт","Модерация"].includes(tab))tab="Звук";problem="";profileInfo="";nickEdit.text=people.find(p=>p.id===me)?.name||me}
        Timer {
            running:soundDialog.testing;interval:40;repeat:true
            onTriggered:soundDialog.peak=Math.min(1,Math.max(0,1+20*Math.log10(Math.max(hub.testLevel(),0.00001))/70))
        }
        background:Rectangle {color:surface;radius:16;border.color:line}
        contentItem:Item {
            ColumnLayout {
                id:settingsNav;anchors.left:parent.left;anchors.top:parent.top;anchors.bottom:parent.bottom;width:176;spacing:7
                LabelText {text:"Настройки";font.bold:true;font.pixelSize:22;Layout.bottomMargin:12}
                Repeater {
                    model:connected?["Звук","Аккаунт","Горячие клавиши","Оверлей","Уведомления","Оформление","Кэш"].concat(admin?["Модерация"]:[]):["Звук","Горячие клавиши","Оверлей","Уведомления","Оформление"]
                    Action {text:modelData;Layout.fillWidth:true;main:soundDialog.tab===text;onClicked:soundDialog.tab=text}
                }
                Item {Layout.fillHeight:true}
                UpdateButton {Layout.fillWidth:true}
            }
            ColumnLayout {
                id:settingsBody;spacing:10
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
                    LabelText { text:"Микрофон";color:dim;Layout.preferredWidth:120 }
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
                    Action {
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
                            Action {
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
                            color:soundDialog.problem?negative:dim
                            text:soundDialog.problem||(deaf?"Сначала включите наушники.":soundDialog.testing?
                                (soundDialog.restoreMic?"Вас слышно только в наушниках. После проверки микрофон снова включится в канале.":"Проверка идёт локально. Собеседники вас не слышат."):
                                "Наденьте наушники, чтобы избежать эха. Во время проверки ваш голос не передаётся в канал.")
                        }
                        LabelText {
                            visible:krisp;Layout.fillWidth:true;wrapMode:Text.Wrap;font.pixelSize:13;color:dim
                            text:"Для сравнения с RNNoise выберите обычный микрофон вместо Krisp."
                        }
                    }
                }
                RowLayout {
                    visible:!videoFull
                    LabelText {text:"Вывод звука";color:dim;Layout.preferredWidth:120}
                    Picker {id:outputPicker;Layout.fillWidth:true;Layout.preferredWidth:260;model:hub.devices(true);currentIndex:hub.deviceIndex(true)
                        onActivated:{
                            if(!hub.chooseDevice(true,currentIndex)){currentIndex=hub.deviceIndex(true);soundDialog.problem="Не удалось переключить вывод звука."}
                            else soundDialog.problem=""
                        }
                    }
                }
                RowLayout {
                    LabelText { text:deaf?"Звук отключён":"Общий звук";color:deaf?negative:dim }
                    Level { id:master;Layout.fillWidth:true;from:0;to:100;value:hub.sound("master",100);enabled:!deaf;onMoved:hub.master(value);Accessible.name:"Общий звук" }
                    LabelText {text:deaf?"0 %":Math.round(master.value)+" %";Layout.preferredWidth:50}
                }
                }
                ColumnLayout {
                    Layout.fillWidth:true;Layout.minimumWidth:0;Layout.alignment:Qt.AlignLeft|Qt.AlignTop
                    visible:soundDialog.tab==="Аккаунт";spacing:9
                    RowLayout {
                        Photo {uid:me;nick:nickEdit.text;width:76;height:76}
                        Action {text:"Выбрать фото";onClicked:profileInfo=hub.avatar()}
                        Action {visible:!!avatars[me];text:"Удалить";danger:true;onClicked:hub.send({op:"avatar",text:""})}
                    }
                    LabelText {text:"Регистрация   ·   "+memberDate(profiles[me]?.created);color:dim;font.pixelSize:13}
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
                                readonly property bool chosen:profiles[me]?.colorIndex===index+1
                                border.width:chosen?3:paletteMouse.containsMouse?2:0
                                border.color:ink
                                LabelText {anchors.centerIn:parent;visible:parent.chosen;text:"✓";font.bold:true;color:dark?"#231d30":"#ffffff"}
                                MouseArea {id:paletteMouse;anchors.fill:parent;hoverEnabled:true;cursorShape:Qt.PointingHandCursor;onClicked:hub.send({op:"color",color:parent.index+1})}
                            }
                        }
                    }
                    LabelText {text:"Отображаемое имя";color:dim}
                    RowLayout {
                        Field {id:nickEdit;maximumLength:32}
                        Action {text:"Сохранить";main:true;onClicked:hub.send({op:"nickname",name:nickEdit.text})}
                    }
                    LabelText {text:"Смена пароля";color:dim}
                    Field {id:oldPassword;placeholderText:"Текущий пароль";echoMode:TextInput.Password}
                    Field {id:newPassword;placeholderText:"Новый пароль · от 8 символов";echoMode:TextInput.Password}
                    RowLayout { Action {text:"Изменить пароль";enabled:oldPassword.text.length>0&&newPassword.text.length>=8;onClicked:{
                        hub.passwordChange(me,oldPassword.text,newPassword.text);oldPassword.clear();newPassword.clear()
                    }}
                        Item {Layout.fillWidth:true}
                        Action {text:"Выйти из аккаунта";danger:true;onClicked:{soundDialog.close();switchServer();forgetAccount()}}
                        Action {visible:!creator;danger:true;text:"Удалить аккаунт";onClicked:deleteDialog.ask("deleteSelf",me)}
                    }
                    LabelText {visible:!!profileInfo;text:profileInfo;color:accent;Layout.fillWidth:true;wrapMode:Text.Wrap}
                }
                ColumnLayout {
                    Layout.fillWidth:true;Layout.minimumWidth:0;Layout.alignment:Qt.AlignLeft|Qt.AlignTop
                    visible:soundDialog.tab==="Горячие клавиши";spacing:9
                    Repeater {
                        model:["Микрофон","Наушники","Нажми и говори"]
                        RowLayout {
                            LabelText {text:modelData;Layout.fillWidth:true}
                            Action {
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
                    LabelText {text:keyError||"Выберите кнопку и нажмите A–Z, цифру, пробел или F1–F12. Можно добавить Ctrl, Shift и Alt. Сочетания работают в голосовом канале и в фоне.";Layout.fillWidth:true;wrapMode:Text.Wrap;color:dim}
                    RemoteCheck {text:"Нажми и говори";checked:ptt;onClicked:{ptt=checked;hub.option("ptt",ptt?1:0)}}
                    LabelText {visible:ptt;text:"Включите микрофон и удерживайте выбранные клавиши во время речи.";Layout.fillWidth:true;wrapMode:Text.Wrap;color:dim}
                }
                ColumnLayout {
                    Layout.fillWidth:true;Layout.minimumWidth:0;Layout.alignment:Qt.AlignLeft|Qt.AlignTop
                    visible:soundDialog.tab==="Оверлей";spacing:9
                    RemoteCheck {text:"Показывать участников поверх окон";checked:overlayEnabled;onClicked:{overlayEnabled=checked;hub.option("overlay",checked?1:0)}}
                    LabelText {text:"Монитор";color:dim}
                    Picker {
                        id:overlayMonitor;Layout.fillWidth:true
                        model:displayOptions.map(s=>s.name)
                        currentIndex:Math.max(0,displayOptions.findIndex(s=>s.key===chosenDisplay))
                        onActivated:{
                            chosenDisplay=displayOptions[currentIndex].key
                            hub.chooseDisplay(chosenDisplay);voiceOverlay.place()
                        }
                    }
                    LabelText {text:"Положение";color:dim}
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
                    LabelText {text:"Аватар и имя говорящего остаются непрозрачными.";color:dim}
                }
                ColumnLayout {
                    Layout.fillWidth:true;Layout.minimumWidth:0;Layout.alignment:Qt.AlignLeft|Qt.AlignTop
                    visible:soundDialog.tab==="Уведомления";spacing:9
                    LabelText {text:"Всплывающие уведомления Remote";font.bold:true}
                    Picker {Layout.fillWidth:true;model:["Отключены","Только упоминания","Все сообщения"];currentIndex:alerts;onActivated:{alerts=currentIndex;hub.notifications(currentIndex);toast.hide()}}
                    LabelText {text:"Положение на экране";color:dim}
                    Picker {Layout.fillWidth:true;enabled:alerts>0;model:["Слева вверху","Справа вверху","Слева внизу","Справа внизу"];currentIndex:toastCorner;onActivated:{toastCorner=currentIndex;hub.option("toastCorner",currentIndex)}}
                    LabelText {text:"Звук сообщений";font.bold:true}
                    Picker {Layout.fillWidth:true;model:["Отключён","Только упоминания","Все сообщения"];currentIndex:audioAlerts;onActivated:{audioAlerts=currentIndex;hub.option("audioAlerts",currentIndex)}}
                    LabelText {text:"Введите @ в чате и выберите участника.";color:dim}
                }
                ColumnLayout {
                    Layout.fillWidth:true;Layout.minimumWidth:0;Layout.alignment:Qt.AlignLeft|Qt.AlignTop
                    visible:soundDialog.tab==="Оформление";spacing:9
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
                                background:Rectangle {radius:12;color:styleCard.hovered?tint:input;border.width:2;border.color:styleCard.index===styleIndex?accent:line}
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
                        Action {text:"Загрузить JSON";main:true;onClicked:{
                            const t=hub.loadTheme()
                            if(t.cancel)return
                            if(!t.name){styleMessage.text="Проверьте структуру JSON и значения цветов #RRGGBB.";return}
                            customStyle=t;applyStyle(4);styleMessage.text="Тема сохранена"
                        }}
                        Action {text:"Сохранить образец";onClicked:styleMessage.text=hub.exportTheme(chosenStyle)?"Файл темы сохранён":"Файл не сохранён"}
                    }
                    LabelText {id:styleMessage;Layout.fillWidth:true;color:dim;wrapMode:Text.Wrap}
                }
                ColumnLayout {
                    Layout.fillWidth:true;Layout.minimumWidth:0;Layout.alignment:Qt.AlignLeft|Qt.AlignTop
                    visible:soundDialog.tab==="Кэш";spacing:12
                    onVisibleChanged:if(visible)cacheSize=hub.cacheBytes(false)
                    LabelText {text:"Изображения и видео · "+(cacheSize/1048576).toFixed(1)+" МБ из 2048 МБ"}
                    Action {text:"Очистить кэш";enabled:!movingFile&&cacheSize>0;onClicked:{
                        fetchIndex=-1;viewer.close()
                        for(let i=0;i<historyModel.count;i++){historyModel.setProperty(i,"localUrl","");historyModel.setProperty(i,"poster","")}
                        cacheSize=hub.cacheBytes(true)
                    }}
                }
                ColumnLayout {
                    Layout.fillWidth:true;Layout.minimumWidth:0;Layout.alignment:Qt.AlignLeft|Qt.AlignTop
                    visible:admin&&soundDialog.tab==="Модерация";spacing:9
                    Layout.fillHeight:true
                    LabelText {text:"Регистрация · "+modeNames[modeKeys.indexOf(registration)];color:dim}
                    RowLayout {
                        visible:registration==="invite"
                        Picker {id:invitePeriod;Layout.fillWidth:true;model:["15 минут","1 час","24 часа","7 дней"];currentIndex:1}
                        Action {text:"Создать приглашение";main:true;onClicked:{moderationInfo="";hub.send({op:"invite",seconds:[900,3600,86400,604800][invitePeriod.currentIndex]})}}
                    }
                    RowLayout {
                        visible:!!issuedCode
                        Field {readOnly:true;text:issuedCode;font.pixelSize:13}
                        Action {text:"Копировать";onClicked:{hub.copyCode(issuedCode);moderationInfo="Скопировано"}}
                    }
                    LabelText {visible:registration==="invite";text:issuedCode?"Одноразовый код до "+memberDate(codeUntil,true):"Каждый код действует один раз.";color:dim}
                    ColumnLayout {
                        visible:registration==="closed";Layout.fillWidth:true
                        RowLayout {
                            Field {id:staffLogin;maximumLength:32;placeholderText:"Логин"}
                            Field {id:staffName;maximumLength:32;placeholderText:"Имя участника"}
                        }
                        RowLayout {
                            Field {id:staffPassword;echoMode:TextInput.Password;placeholderText:"Пароль от 8 символов"}
                            Action {text:"Создать аккаунт";main:true
                                enabled:staffLogin.text.trim().length>=3&&staffName.text.trim().length>=2&&staffPassword.text.length>=8
                                onClicked:{moderationInfo="";hub.send({op:"createAccount",login:staffLogin.text.trim(),name:staffName.text.trim(),password:staffPassword.text});staffPassword.clear()}}
                        }
                    }
                    LabelText {visible:!!moderationInfo;text:moderationInfo;color:accent;Layout.fillWidth:true;wrapMode:Text.Wrap}
                    LabelText {text:"Ограничения · "+Object.keys(limits).filter(id=>features.some(f=>restriction(id,f))).length;color:dim}
                    ListView {
                        Layout.fillWidth:true;Layout.preferredHeight:Math.min(count*43,126);visible:count>0;clip:true;spacing:4
                        model:Object.keys(limits).filter(id=>features.some(f=>restriction(id,f)))
                        delegate:RowLayout {
                            width:ListView.view.width
                            LabelText {Layout.fillWidth:true;text:profiles[modelData]?.name||modelData}
                            Action {text:"Ограничения";enabled:modelData!==me&&(creator||!profiles[modelData]?.admin);onClicked:{limitDialog.uid=modelData;moderationInfo="";limitDialog.open()}}
                        }
                    }
                    LabelText { text:"Заблокированные   /   "+bans.length;color:dim }
                ListView {
                    Layout.fillHeight:true;Layout.fillWidth:true;clip:true;spacing:8
                    model:bans
                    LabelText {visible:bans.length===0;text:"Блокировок нет";color:dim}
                    delegate: RowLayout {
                        width:ListView.view.width
                        property var user:offlineNames.concat(people).find(p=>p.id===modelData)||({id:modelData})
                        LabelText {text:parent.user.name||modelData;Layout.fillWidth:true;MemberClick {who:parent.parent.user}}
                        Action {text:"Разблокировать";onClicked:hub.send({op:"unban",target:modelData})}
                    }
                }

                }
                Item {Layout.fillHeight:true;visible:soundDialog.tab!=="Модерация"}
                Action {text:"Готово";main:true;Layout.alignment:Qt.AlignRight;onClicked:soundDialog.close()}
            }
        }
    }
}
