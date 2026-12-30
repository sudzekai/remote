import QtQuick
import Remote.Chat 1.0
import QtQuick.Effects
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
        if(micMuted!==!micOn)hub.micFeedback(!micOn)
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
    property bool winter:hub.sound("winterDecor",1)!==0
    readonly property color snowColor:dark?"#e2f5ff":"#b3d4ed"
    component SnowCap: Canvas {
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
    component Snowfall: Item {
        id:sky
        anchors.fill:parent;anchors.margins:5;clip:true;enabled:false
        visible:win.winter&&win.visible&&!win.videoFull&&win.visibility!==Window.Minimized
        Repeater {
            model:sky.visible?Math.min(82,Math.ceil(sky.width*sky.height/11700)):0
            Rectangle {
                id:flake
                readonly property real scaleFactor:Math.random()
                readonly property real origin:Math.random()
                readonly property real phase:Math.random()
                property real pass:0
                readonly property real progress:(pass+phase)%1
                width:1.55+scaleFactor*2.7;height:width;radius:width/2
                color:win.snowColor;opacity:(win.dark?.18:.34)+.24*scaleFactor
                x:origin*sky.width+12*Math.sin(progress*11+phase*23)
                y:progress*(sky.height+12)-6
                NumberAnimation on pass {from:0;to:1;duration:Math.round(1000*sky.height/(20+flake.scaleFactor*29))+1800;loops:Animation.Infinite}
            }
        }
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
            SnowCap {}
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
    property var callStats:({})
    property double receivedAt:0
    property int liveSeconds:0
    property double roomMessages:0
    property var sentCounts:({})
    readonly property int callDuration:Math.floor((callStats.callMs||0)/1000)+liveSeconds
    function openProfile(id){
        if(id&&!profiles[id])return
        mini.uid=id
        mini.cover=""
        if(id)hub.send({op:"getBanner",target:id})
        mini.open()
    }
    function clockText(seconds){
        return [Math.floor(seconds/3600),Math.floor(seconds/60)%60,seconds%60].map(n=>String(n).padStart(2,"0")).join(":")
    }
    Timer {interval:500;running:!!callStats.active&&connected;repeat:true
        onTriggered:liveSeconds=Math.max(0,Math.floor((hub.monotonicMs()-receivedAt)/1000))
    }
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
    onJoinedChanged:{if(!joined){speakers=[];backToChat()}syncFeeds()}
    onPeopleChanged:syncFeeds()
    function enlarge(key){
        if(videoFull){setVideoFull(false);return}
        focusFeed=key;setVideoFull(true)
    }
    Popup {
        id:camDialog;modal:true;width:422;padding:20;anchors.centerIn:Overlay.overlay
        background:Rectangle {radius:18;color:surface;border.color:line;Snowfall {}}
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
    Timer {interval:50;running:joined;repeat:true;onTriggered:{
        const next=hub.speakers()
        if(next.join("|")!==win.speakers.join("|"))win.speakers=next
    }}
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
                        Photo {highlight:true;uid:overlayRow.modelData.id;nick:overlayRow.modelData.name;width:32;height:32}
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
    onNoticeChanged:{if(notice)hideNotice.restart();else hideNotice.stop()}
    Timer {id:hideNotice;interval:4800;onTriggered:notice=""}
    function updateMic(on){micOn=hub.mic(on,micName,rn&&!krisp)}
    component Picker:ComboBox {
        implicitHeight:39
        font.pixelSize:14
        contentItem:LabelText { text:parent.displayText;verticalAlignment:Text.AlignVCenter;leftPadding:7;rightPadding:20 }
        background:Rectangle {color:input;border.color:line;radius:8;SnowCap {}}
    }
    component RemoteCheck:CheckBox {
        id:box;spacing:9;padding:4;hoverEnabled:true
        indicator:Rectangle {
            x:box.leftPadding;y:(box.height-height)/2;implicitWidth:21;implicitHeight:21;radius:7
            color:box.checked?brandColor:input;border.width:2
            border.color:box.visualFocus||box.hovered?accent:box.checked?brandColor:line
            LabelText {anchors.centerIn:parent;visible:box.checked;text:"\uf633";font.family:bootstrap.name;color:"white"}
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
        background:Rectangle{color:surface;radius:18;border.color:line;Snowfall {}}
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
        background:Rectangle {color:surface;radius:16;border.color:line;Snowfall {}}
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
    component CreatorMark: LabelText {
        font.family:bootstrap.name;font.pixelSize:17;text:"\uf153"
        color:dark?"#ffd269":"#dc9209";Accessible.name:"Создатель"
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
        SnowCap {raised:true}
        required property string title
        required property string logo
        required property string banner
        property color tint:win.brandColor
        radius:14;color:Qt.darker(headerCard.tint,1.6);clip:true
        gradient:Gradient {
            orientation:Gradient.Horizontal
            GradientStop {position:0;color:Qt.darker(headerCard.tint,1.4)}
            GradientStop {position:1;color:Qt.lighter(headerCard.tint,1.1)}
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
                Layout.preferredWidth:44;Layout.preferredHeight:44;radius:13;color:headerCard.tint
        SnowCap {raised:true}
                LabelText {anchors.centerIn:parent;visible:!headerCard.logo;text:headerCard.title.slice(0,1).toUpperCase();font.pixelSize:21;font.bold:true;color:"white"}
                Image {anchors.fill:parent;source:headerCard.logo;mipmap:true}
            }
            LabelText {text:headerCard.title;Layout.fillWidth:true;font.pixelSize:17;font.bold:true;color:"white";wrapMode:Text.Wrap;maximumLineCount:2;elide:Text.ElideRight;textFormat:Text.PlainText}
        }
    }
    component ServerBadge: Rectangle {
        required property var entry
        width:42;height:42;radius:12;color:Qt.alpha(win.accent,0.17)
        SnowCap {raised:true}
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
        property bool highlight:false
        property int initialSize:14
        color:tint;radius:width*.28;clip:true
        SnowCap {raised:true}
        Rectangle {anchors.fill:parent;z:5;visible:parent.highlight&&win.joined&&win.speakers.includes(parent.uid)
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
    property var drafts:[]
    property var transfers:({})
    property var attachmentFrames:({})
    property bool sending:false
    readonly property bool canPost:!sending&&!textLocked&&drafts.every(f=>f.state==="ready")
    function bytes(n){return (n>=1048576?(n/1048576).toFixed(1)+" МБ":Math.ceil(n/1024)+" КБ").replace(".",",")}
    function media(f){return !f.removed&&(f.kind==="image"||f.kind==="video")}
    function filesOf(m){
        const files=m.attachments||(m.file?[{file:m.file,filename:m.filename,size:m.size}]:[])
        for(let f of files){
            if(!f.kind)f.kind=/\.(jpg|jpeg|png|gif|webp|bmp)$/i.test(f.filename)?"image":/\.(mp4|mov|webm|mkv|avi)$/i.test(f.filename)?"video":/\.(aac|mp3|wav|flac|ogg|opus|m4a)$/i.test(f.filename)?"audio":"file"
            if(!f.removed)hub.fetchFile(f,media(f)||f.kind==="audio"?"auto":"check")
        }
        return files
    }
    Popup {
        id:mediaMenu;parent:Overlay.overlay;modal:true;focus:true;padding:5;width:185
        property var file
        function at(f,pos){
            file=f;x=Math.max(6,Math.min(pos.x,win.width-width-6))
            y=Math.max(6,Math.min(pos.y,win.height-implicitHeight-6));open()
        }
        background:Rectangle {color:surface;border.color:line;radius:13;Snowfall {}}
        contentItem:Action {text:"Сохранить как…";onClicked:{mediaMenu.close();hub.fetchFile(mediaMenu.file,"save")}}
    }
    component Cover:Image {
        id:pic;asynchronous:true;autoTransform:true;clip:true
        fillMode:Image.PreserveAspectCrop;sourceSize.width:720
        layer.enabled:true
        layer.effect: MultiEffect {maskEnabled:true;maskSource:roundMask}
        Rectangle {id:roundMask;anchors.fill:parent;radius:12;layer.enabled:true;visible:false;color:ink}
    }
    component Ring: Rectangle {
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
    component FileTile:Rectangle {
        id:tile;required property var file
        property var gallery:[]
        property int place:0
        readonly property var job:transfers[file.file]||({})
        readonly property bool missing:!!file.removed||job.state==="removed"
        readonly property bool ready:job.state==="ready"
        readonly property bool visual:media(file)&&!missing
        readonly property bool active:job.state==="queued"||job.state==="active"
        radius:12;color:tint
        LabelText {visible:tile.missing;anchors.centerIn:parent;text:"Вложение удалено";color:dim}
        readonly property real ratio:poster.implicitHeight>0&&poster.implicitWidth>0?poster.implicitWidth/poster.implicitHeight:16/9
        Cover {id:poster;anchors.fill:parent;visible:tile.visual
            sourceSize.width:Math.max(256,Math.ceil(width*Screen.devicePixelRatio/128)*128)
            fillMode:{
                const relative=tile.ratio*height/Math.max(1,width)
                return tile.gallery.length>1&&Math.min(relative,1/relative)>=.85?Image.PreserveAspectCrop:Image.PreserveAspectFit
            }
            source:!visible?"":tile.file.kind==="video"?attachmentFrames[tile.file.file]||"":tile.job.url||""}
        Ring {visible:!tile.missing&&(!tile.visual||!tile.ready||tile.file.kind==="video")
            x:tile.visual?(parent.width-width)/2:8;anchors.verticalCenter:parent.verticalCenter;kind:tile.file.kind;filename:tile.file.filename||"";job:tile.job}
        MouseArea {anchors.fill:parent;enabled:!tile.missing;acceptedButtons:Qt.LeftButton|Qt.RightButton;cursorShape:Qt.PointingHandCursor
            onClicked:mouse=>{
                if(!tile.ready)hub.fetchFile(tile.file,tile.active?"cancel":"get")
                else if(mouse.button===Qt.RightButton)mediaMenu.at(tile.file,mapToItem(Overlay.overlay,mouse.x,mouse.y))
                else if(tile.visual)viewer.show(tile.gallery,tile.place)
                else hub.fetchFile(tile.file,"open")
            }
        }
        RowLayout {anchors.fill:parent;anchors.leftMargin:tile.visual?6:58;anchors.rightMargin:6
            visible:!tile.missing&&(!tile.visual||!tile.ready)
            ColumnLayout {Layout.fillWidth:true;spacing:2;Layout.alignment:Qt.AlignBottom;Layout.bottomMargin:tile.visual?5:9
                RowLayout {visible:!tile.visual;Layout.fillWidth:true
                    LabelText {Layout.maximumWidth:Math.max(28,tile.width-208);text:tile.file.filename||"";elide:Text.ElideMiddle}
                    LabelText {color:dim;visible:!tile.active;text:"· "+bytes(tile.file.size||0)}
                    Item {Layout.fillWidth:true}
                }
                LabelText {visible:!tile.ready;Layout.fillWidth:true;color:tile.job.error?negative:dim;font.pixelSize:12
                    text:tile.active?bytes(tile.job.done)+" / "+bytes(tile.file.size)+" · "+Math.floor(tile.job.done*100/tile.file.size)+"%":tile.job.error?"Повторить · "+tile.job.error:"Скачать"}
                Loader {active:tile.file.kind==="audio"&&tile.ready;Layout.fillWidth:true
                    sourceComponent:RowLayout {
                        MediaPlayer {id:song;source:tile.job.url||"";audioOutput:AudioOutput {volume:master.value/100}}
                        ToolIcon {glyph:song.playing?"\uf4c3":"\uf4f4";hint:song.playing?"Пауза":"Слушать";onClicked:song.playing?song.pause():song.play()}
                        Level {Layout.fillWidth:true;to:Math.max(1,song.duration);value:song.position;onMoved:song.position=value}
                    }
                }
            }
            ToolIcon {visible:tile.active&&(!tile.visual||tile.width>185);glyph:"\uf659";hint:"Отменить скачивание";onClicked:hub.fetchFile(tile.file,"cancel")}
            ToolIcon {visible:tile.ready&&!tile.visual;glyph:"\uf3d8";hint:"Открыть папку";onClicked:hub.openDownloads()}
        }
    }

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
        viewer.close();mediaMenu.close()
        depth=m.storage?.Depth||150;attachmentLimit=m.storage?.MaxMB||100
        historyModel.clear()
        for(const msg of (m.history||[]))addMessage(msg)

    }

    component LabelText: Text {
        color: ink; font.pixelSize: 14; font.family: "Segoe UI"
        elide: Text.ElideRight; textFormat: Text.PlainText
    }
    component Action: Button {
        id: a
        property string symbol:""
        property bool main: false
        property bool danger: false
        implicitHeight: 39; leftPadding: 14; rightPadding: 14
        opacity: enabled ? 1 : .5
        contentItem: LabelText {
            leftPadding:a.symbol?22:0
            LabelText {anchors.left:parent.left;anchors.verticalCenter:parent.verticalCenter
                font.family:bootstrap.name;text:a.symbol;color:parent.color;font.pixelSize:16}
            text: a.text; horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
            font.weight: Font.DemiBold
            color: a.main ? "white" : a.danger ? negative : ink
        }
        background: Rectangle {
            SnowCap {}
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
        background: Rectangle { radius: 10; color: win.input; border.color: f.activeFocus ? accent : line;SnowCap {} }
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
        background:Rectangle {color:surface;Snowfall {}}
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
            Action {symbol:"\uf64d";text:"Добавить сервер";Layout.fillWidth:true;main:true;onClicked:goServer(-1)}
            Action {text:"Remote Admin";Layout.fillWidth:true;onClicked:{serverDrawer.close();adminPanel.openPanel()}}
            Action {text:"Экран входа";Layout.fillWidth:true;onClicked:{serverDrawer.close();switchServer()}}
        }
    }
    Popup {
        id:removeConfirm;property int idx:-1;modal:true;anchors.centerIn:Overlay.overlay;padding:20
        background:Rectangle {radius:14;color:surface;Snowfall {}}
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
    property int alerts:hub.sound("notifications",1)
    property int toastCorner:hub.sound("toastCorner",3)
    property int audioAlerts:hub.sound("audioAlerts",hub.sound("notifications",2))
    property string replying:""
    property string jumped:""
    readonly property var chatPalette:({ink:ink,dim:dim,line:line,accent:accent,positive:positive,negative:negative})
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
    QtObject {
        id:followEnd
        property bool running:false
        function stop(){running=false}
        function restart(){running=true;settleChat.restart()}
    }
    // A delegate can be created before its Qt Quick layout has a width.
    // Reconcile the end position after the next few layout turns.
    Timer {
        id:settleChat;interval:60;repeat:true
        property int attempts:0
        onRunningChanged:if(running)attempts=0
        onTriggered:{
            if(!followEnd.running||++attempts>8){stop();return}
            messages.scrollToLatest()
        }
    }
    onSearchingChanged:if(searching)followEnd.stop()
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
            const tag=hub.mentionsMe(m.text||"",chatMembers,me)
            if(alerts===2||(alerts===1&&tag))toast.present(m,tag)
            if(audioAlerts===2||(audioAlerts===1&&tag))hub.messageSound(tag)
        }
        const files=filesOf(m)
        historyModel.append({attachmentsJSON:JSON.stringify(files),rawText:(m.text||"")+" "+files.map(f=>f.filename).join(" "),removed:!!m.removed,mid:m.mid||"",uid:m.id,author:m.name,replyId:m.reply||"",sourceText:m.text||"",fileId:m.file||"",fileName:m.filename||files[0]?.filename||"",fileBytes:m.size||0,thumb:m.thumb||"",whenText:Qt.formatTime(new Date(m.time),"hh:mm"),own:m.id===me})
        if(historyModel.count>depth)historyModel.remove(0)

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
        function onDraftsChanged(items){drafts=items}
        function onDownloadChanged(id,item){transfers=Object.assign({},transfers,{[id]:item})}
        function onLatency(ms){ping=ms}
        function onSnapshot(key,image,blur){if(feeds.includes(key)){let map=Object.assign({},shots);map[key]={image:image,blur:blur};shots=map}}
        function onPosterReady(id,jpeg){attachmentFrames=Object.assign({},attachmentFrames,{[id]:"data:image/jpeg;base64,"+jpeg})}
        function onNote(text){notice=text}
        function onStats(text){metrics=text}
        function onEnded(){presenting=false;metrics=""}
        function onCameraEnded(){cameraOn=false}
        function onOffline(why){
            toast.hide();replying="";jumped="";followEnd.stop()
            typists=[];composer.stopTyping();joined=false;deaf=false;micOn=false;presenting=false;notice="";shareDialog.close();camDialog.close();cameraOn=false
            win.setVideoFull(false);sharing=""
            mini.close();mini.cover="";callStats={};sentCounts={};liveSeconds=0;busy=false;connected=false;offlineNames=[];soundDialog.close();expanded=false;error=why;admin=false
            limits={};issuedCode="";moderationInfo="";staffPassword.clear();staffLogin.clear();staffName.clear()
            limitDialog.close();deleteDialog.close();registration="open"
            mediaMenu.close();transfers={};attachmentFrames={};sending=false;ping=-1;previewQueue=[];searching=false;searchWords.clear();bySender.clear();historyModel.clear();people=[];bans=[];avatars={};roomIcon="";roomBanner="";profileInfo="";serverDrawer.close();viewer.close();composer.clear();creator=false;memberMenu.close()
        }
        function onEventData(m) {
            switch(m.op){
            case "batch":
                sending=false;hub.batchResult(m.ok)
                if(m.ok){replying="";composer.clear();composer.forceActiveFocus();searching=false;scrollDown()}
                else notice="Не удалось отправить. Повторите загрузку"
                break
            case "limits":
                clockOffset=m.now-Date.now();serverClock=m.now;limits=m.items
                if(voiceLocked&&joined)toggleJoin()
                if(screenLocked){shareDialog.close();if(presenting)hub.stopShare()}
                if(cameraLocked){camDialog.close();if(cameraOn)hub.stopCamera()}
                if(textLocked){composer.stopTyping();hub.batchResult(true)}
                break
            case "invite":
                if(admin){issuedCode=m.code;codeUntil=m.expires;moderationInfo=""}
                break
            case "accountDeleted":
                forgetAccount();hub.closeRoom("Аккаунт удалён");break
            case "userDeleted":{
                if(mini.uid===m.id)mini.close()
                if(toast.sender===m.id)toast.hide()
                for(let j=historyModel.count-1;j>=0;--j)if(historyModel.get(j).uid===m.id)historyModel.remove(j)
                const nextAvatars=Object.assign({},avatars);delete nextAvatars[m.id];avatars=nextAvatars
                if(memberMenu.targetId===m.id)memberMenu.close()
                if(limitDialog.uid===m.id)limitDialog.close()
                break
            }
            case "removed":
                viewer.close()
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
                callStats={};sentCounts={};liveSeconds=0;roomMessages=0
                acceptLogin(m.id,!!m.remembered)
                password.clear();inviteInput.clear();registerMode=false
                Qt.callLater(()=>composer.forceActiveFocus())
                storageConfig(m)
                break
            case "userBanner":
                if(m.id===mini.uid)mini.cover=m.data||""
                break
            case "people":
                receivedAt=hub.monotonicMs();liveSeconds=0;callStats=m.stats||{}
                roomMessages=callStats.messages||0;sentCounts={}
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
            case "chat":
                if(m.roomCount!==undefined){
                    roomMessages=m.roomCount
                    const counts=Object.assign(Object.create(null),sentCounts)
                    counts[m.id]=m.sentCount;sentCounts=counts
                }
                typingStatus(m.id,false);addMessage(m,true);break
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
                            LabelText { text:modelData.addr;color:dim;width:parent.width }
                        }
                        MouseArea { anchors.fill:parent;enabled:!busy;onClicked:choose(index);cursorShape:Qt.PointingHandCursor }
                    }
                }
                Action { symbol:"\uf64d";text:"Добавить сервер";enabled:!busy;onClicked:choose(-1) }
                Action {text:"Remote Admin";enabled:!busy;onClicked:adminPanel.openPanel()}
                LabelText { text:"Учётные записи хранятся на каждом\nсервере отдельно.";color:dim;lineHeight:1.35 }
            }
            Rectangle {
                Layout.preferredWidth: 470;Layout.fillWidth:true; implicitHeight:form.implicitHeight+56
                radius:22;color:surface;border.color:line
            Snowfall {}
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
            Snowfall {}
            ColumnLayout {
                anchors.fill:parent;anchors.margins:16;spacing:14
                Action {
                    Layout.fillWidth:true;implicitHeight:36;text:"Remote"
                    onClicked:serverDrawer.open()
                    contentItem:Item {
                        Row {anchors.centerIn:parent;spacing:8
                            Image {source:"qrc:/remote.png";width:21;height:21;mipmap:true}
                            LabelText {anchors.verticalCenter:parent.verticalCenter;text:"Remote";font.bold:true;font.pixelSize:15}
                        }
                    }
                }
                ServerHeader {
                    title:serverName;logo:roomIcon;banner:roomBanner;Layout.fillWidth:true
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
                    contentItem:LabelText {text:"ГОЛОСОВОЙ ЧАТ   |   "+voicePeople.length;color:voiceSpace?accent:dim;font.pixelSize:12;font.bold:true
                        LabelText {anchors.right:parent.right;anchors.verticalCenter:parent.verticalCenter;font.family:bootstrap.name;text:"\uf285";color:parent.color}
                    }
                    background:Rectangle {radius:9;color:parent.hovered?tint:"transparent";SnowCap {}}
                    onClicked:openVoice()
                }
                Rectangle {
                    visible:!!firstScreen;Layout.fillWidth:true;implicitHeight:Math.min(win.height*.14,112);radius:12;color:input
                    Cover {anchors.fill:parent;anchors.margins:3;fillMode:Image.PreserveAspectFit;source:shots[firstScreen]?.image||""}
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

                RowLayout {
                    visible:!!callStats.active;Layout.fillWidth:true
                    LabelText {text:"Звонок";color:dim;font.pixelSize:13;Layout.fillWidth:true}
                    LabelText {text:clockText(callDuration);color:positive;font.pixelSize:13}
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
                    readonly property string nickname:people.find(p=>p.id===me)?.name||me
                    Accessible.name:"Настройки аккаунта · "+nickname
                    background:Rectangle {radius:13;color:accountCard.hovered?tint:input;border.color:accountCard.activeFocus?accent:line;SnowCap {}}
                    contentItem:RowLayout {
                        spacing:10
                        Photo {uid:me;nick:accountCard.nickname;Layout.preferredWidth:38;Layout.preferredHeight:38;MemberClick {who:win.profiles[win.me]||({})}}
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
                visible:!!notice&&!videoFull;z:5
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
            Snowfall {}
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
                            Cover {anchors.fill:parent;anchors.margins:4;visible:tile.screen&&!tile.chosen;source:shots["V"+tile.uid]?.blur||"";smooth:true;opacity:0.6}
                            Photo {
                                uid:tile.uid;nick:tile.modelData.name;highlight:false;initialSize:Math.max(11,width*.38)
                                visible:!tile.screen&&!tile.cam;anchors.centerIn:parent
                                width:Math.max(1,Math.min(parent.width*.5,parent.height*.46,112));height:width
                            }
                            Rectangle {
                                id:streamMask;visible:false;layer.enabled:picture.layer.enabled
                                width:picture.width;height:picture.height;radius:Math.max(0,tile.radius-4)
                            }
                            VideoOutput {
                                layer.enabled:visible&&!win.videoFull
                                layer.effect:MultiEffect {maskEnabled:true;maskSource:streamMask}
                                id:picture;anchors.fill:parent;anchors.margins:videoFull?0:4;visible:!!tile.stream
                                fillMode:VideoOutput.PreserveAspectFit
                                function bindVideo(){hub.detachSink(videoSink);clearOutput();if(tile.stream)hub.attach(tile.stream,videoSink)}
                                Component.onCompleted:bindVideo()
                                Connections {target:tile;function onStreamChanged(){Qt.callLater(picture.bindVideo)}}
                            }
                            LabelText {visible:tile.screen&&!tile.chosen;anchors.centerIn:parent;font.family:bootstrap.name;font.pixelSize:28;color:shots["V"+tile.uid]?"white":ink;text:tile.uid===me?"\uf301":"\uf341"}
                            Rectangle {
                                anchors.left:parent.left;anchors.bottom:parent.bottom;anchors.margins:9
                                readonly property bool controls:tile.chosen&&tile.screen&&tile.uid!==win.me
                                readonly property int available:Math.max(0,tile.width-(controls?257:18))
                                visible:!win.videoFull&&available>32&&tile.height>42
                                radius:9;width:Math.min(available,nameLabel.implicitWidth+20);height:26
                                color:Qt.alpha(win.surface,.9);border.color:Qt.alpha(win.ink,.1)
                                LabelText {id:nameLabel;anchors.centerIn:parent;width:parent.width-18
                                    text:tile.modelData.name||tile.uid;font.pixelSize:13;font.weight:Font.DemiBold;elide:Text.ElideRight}
                            }
                            Rectangle {
                                anchors.fill:parent;radius:tile.radius;color:"transparent";border.width:3
                                visible:!win.videoFull&&win.speakers.includes(tile.uid);border.color:win.positive
                            }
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
                    WheelHandler {
                        acceptedModifiers:Qt.NoModifier
                        onWheel:event=>{
                            if(!event.angleDelta.y&&!event.pixelDelta.y){event.accepted=false;return}
                            followEnd.stop();messages.cancelFlick()
                            const distance=event.pixelDelta.y?event.pixelDelta.y*1.6:event.angleDelta.y*1.15
                            const maxY=messages.originY+Math.max(0,messages.contentHeight-messages.height)
                            messages.contentY=Math.max(messages.originY,Math.min(maxY,messages.contentY-distance))
                            event.accepted=true
                        }
                    }
                    ToolIcon {
                        parent:messages;z:20
                        anchors.right:parent.right;anchors.bottom:parent.bottom;anchors.margins:14
                        visible:messages.visible&&!messages.atYEnd&&messages.contentHeight>messages.height
                        glyph:"\uf128";size:21;implicitWidth:42;implicitHeight:42;active:true
                        hint:"К последним сообщениям"
                        onClicked:{searching=false;win.scrollDown()}
                    }
                    function scrollToLatest(){
                        if(!followEnd.running||dragging||!visible||searching)return
                        if(count===0)return
                        forceLayout()
                        const last=itemAtIndex(count-1)
                        if(last&&last.height>0){
                            contentY=Math.max(originY,last.y+last.height-height)
                        }else positionViewAtIndex(count-1,ListView.End)
                    }
                    onContentHeightChanged:if(followEnd.running)Qt.callLater(scrollToLatest)
                    onHeightChanged:if(followEnd.running)Qt.callLater(scrollToLatest)
                    onDraggingChanged:if(dragging)followEnd.stop()
                    onVisibleChanged:if(visible&&followEnd.running)Qt.callLater(scrollToLatest)
                    LabelText { anchors.centerIn:parent;visible:!historyModel.count;color:dim;text:"Сообщений пока нет" }
                    delegate:RowLayout {
                        id:messageRow
                        onHeightChanged:if(followEnd.running)Qt.callLater(messages.scrollToLatest)
                        onYChanged:if(followEnd.running&&index===messages.count-1)Qt.callLater(messages.scrollToLatest)
                        readonly property var items:JSON.parse(model.attachmentsJSON||"[]")
                        readonly property var album:items.filter(f=>win.media(f))
                        visible:win.matches(model)
                        height:visible?implicitHeight+15:0
                        width:messages.width;spacing:11
                        HoverHandler {id:rowHover}
                        Photo {uid:model.uid;nick:author;Layout.preferredWidth:36;Layout.preferredHeight:36;Layout.alignment:Qt.AlignTop;MemberClick {who:win.profiles[model.uid]||({})}}
                        ColumnLayout {
                            Layout.fillWidth:true;Layout.minimumWidth:0;spacing:3
                            RowLayout {
                                Layout.fillWidth:true;spacing:9
                                LabelText {
                                    text:author;color:win.jumped===model.mid?accent:nickColor(model.uid);font.weight:Font.DemiBold
                                    Layout.maximumWidth:Math.max(60,messageRow.width-205)
                                    MemberClick {who:win.profiles[model.uid]||({})}
                                }
                                LabelText {visible:!!win.jumped&&win.jumped===model.mid;text:"\uf132";font.family:bootstrap.name;color:accent}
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
                            Item {
                                id:bodySlot
                                visible:!!model.sourceText;Layout.fillWidth:true;Layout.minimumWidth:0
                                implicitHeight:chatText.implicitHeight
                                ChatMarkdown {
                                    id:chatText
                                    width:parent.width
                                    // Only allocate a viewport-sized texture even for a long message.
                                    height:Math.min(implicitHeight,Math.max(800,messages.height+128))
                                    y:implicitHeight<=height?0:Math.min(implicitHeight-height,Math.max(0,
                                        Math.floor((messages.contentY-messageRow.y-bodySlot.y)/64)*64))
                                    offset:y
                                    source:model.sourceText||""
                                    members:source.includes("@")?win.chatMembers:({})
                                    styleColors:win.chatPalette
                                    onOpenLink:url=>{if(!hub.openChatLink(url))notice="Не удалось открыть ссылку"}
                                    onCopied:notice="Код скопирован"
                                    ToolTip.visible:hoveredLink.length>0
                                    ToolTip.text:hoveredLink
                                    ToolTip.delay:400
                                }
                            }
                            LabelText {visible:model.removed;text:"Вложение удалено";color:dim;font.italic:true}
                            Item {
                                id:mosaic
                                visible:messageRow.album.length>0
                                Layout.fillWidth:true;Layout.minimumWidth:0
                                Layout.maximumWidth:Math.min(1160,Math.max(1,messages.width-48))
                                readonly property bool single:messageRow.album.length===1
                                readonly property real ratio:tiles.count?(tiles.itemAt(0)?.ratio||16/9):16/9
                                implicitHeight:Math.max(Math.min(width,single?96:200),
                                    Math.min(messages.height*.88,width*(single?1:.618034)/ratio))
                                function cell(index,count){
                                    let x=0,y=0,w=width,h=height
                                    for(let k=0;k<count-1;k++){
                                        const a=Math.round((w-5)*.618034),b=Math.round((h-5)*.618034)
                                        switch(k%4){
                                        case 0:
                                            if(index===k)return Qt.rect(x,y,a,h)
                                            x+=a+5;w-=a+5;break
                                        case 1:
                                            if(index===k)return Qt.rect(x,y,w,b)
                                            y+=b+5;h-=b+5;break
                                        case 2:
                                            if(index===k)return Qt.rect(x+w-a,y,a,h)
                                            w-=a+5;break
                                        case 3:
                                            if(index===k)return Qt.rect(x,y+h-b,w,b)
                                            h-=b+5;break
                                        }
                                    }
                                    return Qt.rect(x,y,w,h)
                                }
                                Repeater {id:tiles;model:messageRow.album
                                    FileTile {
                                        required property var modelData
                                        required property int index
                                        file:modelData;gallery:messageRow.album;place:index
                                        readonly property rect area:mosaic.cell(index,gallery.length)
                                        x:area.x;y:area.y;width:Math.max(1,area.width);height:Math.max(1,area.height);clip:true
                                    }
                                }
                            }
                            Repeater {model:messageRow.items.filter(f=>!win.media(f))
                                FileTile {required property var modelData;file:modelData;Layout.fillWidth:true;Layout.maximumWidth:480
                                    Layout.preferredHeight:file.kind==="audio"?86:60}
                            }
                        }
                    }
                }
                RowLayout {
                    visible:drafts.length>0&&!voiceSpace;Layout.fillWidth:true;spacing:6;enabled:!sending
                    Repeater {
                        model:drafts.length
                        Rectangle {
                            id:card;required property int index
                            readonly property var job:drafts[index]||({})
                            readonly property bool picture:job.kind==="image"
                            readonly property bool movie:job.kind==="video"
                            Layout.preferredWidth:Math.min(116,(messages.width-24)/5);Layout.preferredHeight:100;radius:12
                            color:Qt.alpha(job.kind==="audio"?positive:accent,.28)
                            Cover {anchors.fill:parent;source:card.movie?attachmentFrames[card.job.id]||"":card.picture&&card.job.state!=="preparing"?card.job.url||"":""}
                            Ring {anchors.centerIn:parent;kind:card.job.kind||"";filename:card.job.name||"";job:card.job
                                visible:!card.picture||card.job.state!=="ready"}
                            LabelText {anchors.bottom:parent.bottom;anchors.bottomMargin:7;x:5;width:parent.width-10;horizontalAlignment:Text.AlignHCenter
                                visible:!card.movie&&!card.picture;text:card.job.name||"";font.pixelSize:11;elide:Text.ElideMiddle}
                            Action {visible:card.picture;anchors.bottom:parent.bottom;width:parent.width;height:24;padding:1;enabled:card.job.state!=="preparing"
                                symbol:card.job.original?"":"\uf633";text:card.job.original?"Оригинал":"Сжать";onClicked:hub.draftAction(card.job.id,"toggle")}
                            ToolIcon {anchors.centerIn:parent;visible:card.job.state==="error";hint:card.job.error||"Повторить";glyph:"\uf130";onClicked:hub.draftAction(card.job.id,"retry")}
                            ToolIcon {anchors.right:parent.right;glyph:"\uf659";hint:"Убрать";implicitWidth:26;implicitHeight:26;onClicked:hub.draftAction(card.job.id,"remove")}
                        }
                    }
                    Item {Layout.fillWidth:true}
                }
                DropArea {
                    parent:messages;anchors.fill:parent;z:30;enabled:!textLocked&&!sending
                    onEntered:d=>{if(!d.hasUrls)d.accepted=false}
                    onDropped:d=>{if(d.hasUrls){hub.attachUrls(d.urls);d.acceptProposedAction()}}
                    Rectangle {visible:parent.containsDrag;anchors.fill:parent;radius:16;color:Qt.alpha(surface,.94);border.color:accent;border.width:2
                        LabelText {anchors.centerIn:parent;text:"Отпустите файлы здесь · до 5 вложений";color:accent}}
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
                    ToolIcon {glyph:"\uf4b3";implicitHeight:46;size:26;reinforced:true;enabled:!sending&&!textLocked;hint:"Вложить файл до "+attachmentLimit+" МБ";onClicked:hub.sendFile()}
                    ScrollView {
                        Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredHeight:Math.max(46,Math.min(136,composer.contentHeight+24))
                        clip:true;ScrollBar.horizontal.policy:ScrollBar.AlwaysOff
                        TextArea { id:composer;enabled:!textLocked&&!sending;placeholderText:textLocked?"Отправка ограничена · "+restrictionText(restriction(me,"text")):"Сообщение"
                        wrapMode:TextEdit.Wrap;selectByMouse:true;font.pixelSize:15
                        color:ink;selectionColor:win.brandColor;placeholderTextColor:dim
                        padding:12;leftPadding:14
                        background:Rectangle {radius:10;color:win.input;border.color:composer.activeFocus?accent:line;SnowCap {}}
                        onPressed: { forceActiveFocus() }
                        persistentSelection:true
                        MouseArea {
                            anchors.fill:parent;acceptedButtons:Qt.RightButton
                            onPressed:mouse=>{
                                const i=composer.positionAt(mouse.x,mouse.y)
                                if(!composer.selectedText||i<composer.selectionStart||i>composer.selectionEnd){mouse.accepted=false;return}
                                const point=mapToItem(Overlay.overlay,mouse.x,mouse.y)
                                formatMenu.start=composer.selectionStart;formatMenu.end=composer.selectionEnd
                                formatMenu.x=Math.max(6,Math.min(point.x,win.width-formatMenu.width-6))
                                formatMenu.y=Math.max(6,Math.min(point.y,win.height-formatMenu.implicitHeight-6))
                                formatMenu.open()
                            }
                        }
                        function decorate(mark){
                            const start=selectionStart,end=selectionEnd
                            insert(end,mark);insert(start,mark)
                            select(start+mark.length,end+mark.length)
                        }
                        Keys.priority:Keys.BeforeItem
                        Keys.onPressed:event=>{
                            if(event.modifiers===Qt.ControlModifier){
                                const mark=event.key===Qt.Key_B?"**":event.key===Qt.Key_I?"*":event.key===Qt.Key_U?"++":""
                                if(mark){event.accepted=true;decorate(mark);return}
                            }
                            if((event.key===Qt.Key_Return||event.key===Qt.Key_Enter)&&!(event.modifiers&Qt.ShiftModifier)&&!inputMethodComposing){
                                event.accepted=true
                                if(!event.isAutoRepeat)submit()
                            }else if(event.key===Qt.Key_Escape&&replying){replying="";event.accepted=true}
                            else if(event.matches(StandardKey.Paste)){
                                event.accepted=true
                                if(!event.isAutoRepeat&&!sending&&!hub.pasteAttachment())composer.paste()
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
                            if((!text.trim()&&!drafts.length)||!canPost)return
                            if(Array.from(text.trim()).length>2000){notice="В сообщении больше 2000 символов";return}
                            stopTyping()
                            if(drafts.length){sending=true;hub.send({op:"chat",text:text,reply:replying,files:drafts.map(f=>f.key)});return}
                            hub.send({op:"chat",text:text,reply:replying});replying=""
                            searching=false;clear();forceActiveFocus();scrollDown()
                        }
                        }
                    }
                    ToolIcon {glyph:"\uf6b9";size:21;hint:"Отправить";enabled:canPost;active:true;implicitHeight:46;onClicked:composer.submit() }
                }
            }
        }
        Rectangle {
            visible:!expanded;Layout.preferredWidth:Math.min(282,win.width*.238);Layout.fillHeight:true;color:surface;radius:16
            Snowfall {}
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
                                    LabelText {text:modelData.name||"";Layout.maximumWidth:Math.max(55,roster.width-86-(modelData.creator?22:0)-(modelData.id===me?24:0));font.weight:Font.DemiBold;color:nickColor(modelData.id)}
                                    CreatorMark {visible:!!modelData.creator}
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
    Popup {
        id:formatMenu;parent:Overlay.overlay;modal:true;focus:true;padding:6;width:218
        property int start:0
        property int end:0
        background:Rectangle {radius:12;color:win.surface;border.color:win.line}
        contentItem:Column {
            spacing:2
            Repeater {
                model:[["Жирный","**"],["Курсив","*"],["Зачёркнутый","~~"],["Подчёркнутый","++"],
                       ["Выделение","=="],["Спойлер","||"],["Верхний индекс","^"],["Нижний индекс","~"],
                       ["Код","\x60"],["Блок кода","\x60\x60\x60\n","\n\x60\x60\x60"],["Цитата","> ",""],["Ссылка","[","](https://)"]]
                Button {
                    required property var modelData
                    width:formatMenu.availableWidth;height:32;hoverEnabled:true
                    background:Rectangle {radius:7;color:parent.hovered?win.hover:"transparent"}
                    contentItem:LabelText {leftPadding:7;text:parent.modelData[0];verticalAlignment:Text.AlignVCenter}
                    onClicked:{
                        const a=formatMenu.start,b=formatMenu.end
                        const before=modelData[1],after=modelData[2]??before
                        let value=composer.text.slice(a,b)
                        if(before==="> ")value=value.replace(/\n/g,"\n> ")
                        const prefix=(before.length>=3&&before.endsWith("\n")||before==="> ")&&a>0&&composer.text[a-1]!=="\n"?"\n"+before:before
                        const suffix=after.startsWith("\n")&&b<composer.length&&composer.text[b]!=="\n"?after+"\n":after
                        formatMenu.close();composer.forceActiveFocus()
                        composer.remove(a,b);composer.insert(a,prefix+value+suffix)
                        const pos=a+prefix.length+value.length
                        if(before==="[")composer.select(pos+2,pos+10)
                        else composer.select(a+prefix.length,pos)
                    }
                }
            }
        }
    }
    component StatLine: RowLayout {
        required property string caption
        required property string value
        property color tone:win.ink
        Layout.fillWidth:true;spacing:10
        LabelText {text:parent.caption;color:win.dim;Layout.fillWidth:true;font.pixelSize:13}
        LabelText {text:parent.value;color:parent.tone;font.weight:Font.DemiBold;font.pixelSize:13}
    }
    Popup {
        id:mini;parent:Overlay.overlay;modal:true;focus:true;padding:14
        anchors.centerIn:parent;width:Math.min(372,win.width-24)
        property string uid:""
        property string cover:""
        readonly property var user:win.profiles[uid]||({})
        readonly property bool personal:uid!==""
        readonly property color tint:personal?win.nickColor(uid):win.brandColor
        background:Rectangle {radius:19;color:win.surface;border.color:win.line}
        contentItem:ColumnLayout {
            spacing:13
            ServerHeader {
                Layout.fillWidth:true;Layout.preferredHeight:121
                title:mini.personal?(mini.user.name||mini.uid):win.serverName
                tint:mini.tint
                logo:mini.personal?(win.avatars[mini.uid]||""):win.roomIcon
                banner:mini.personal?mini.cover:win.roomBanner
            }
            RowLayout {
                Layout.fillWidth:true
                Rectangle {width:8;height:8;radius:4;color:mini.personal&&mini.user.away?win.dim:win.positive}
                LabelText {Layout.fillWidth:true;color:win.dim;font.pixelSize:13
                    text:mini.personal?(mini.user.away?"Не в сети":"В сети"):(win.people.length+" в сети · "+(win.people.length+win.offlineNames.length)+" участников")}
                LabelText {visible:mini.personal;color:mini.tint;font.bold:true;text:mini.user.creator?"Создатель":mini.user.admin?"Администратор":"Участник";font.pixelSize:12}
            }
            Rectangle {
                Layout.fillWidth:true;implicitHeight:details.implicitHeight+26;radius:12;color:win.input
                ColumnLayout {
                    id:details;anchors.fill:parent;anchors.margins:13;spacing:12
                    StatLine {visible:!mini.personal;caption:"Текущий звонок";value:win.callStats.active?win.clockText(win.callDuration):"Нет звонка";tone:win.callStats.active?win.positive:win.dim}
                    StatLine {caption:mini.personal?"В голосовом":"Всего в голосовом"
                        value:win.clockText(Math.floor((mini.personal?(mini.user.voiceMs||0):(win.callStats.totalMs||0))/1000)+(!mini.personal||mini.user.voice?win.liveSeconds:0))}
                    StatLine {caption:"Сообщения";value:String(mini.personal?(win.sentCounts[mini.uid]??mini.user.messages??0):win.roomMessages)}
                    StatLine {visible:mini.personal;caption:"Регистрация";value:win.memberDate(mini.user.created)}
                    StatLine {visible:mini.personal;caption:"Последний онлайн";value:mini.user.away?win.memberDate(mini.user.lastSeen,true):"Сейчас"}
                }
            }
            Action {text:"Закрыть";Layout.fillWidth:true;onClicked:mini.close()}
        }
    }
    component MemberClick: MouseArea {
        required property var who
        anchors.fill:parent;acceptedButtons:Qt.LeftButton|Qt.RightButton
        enabled:!!who?.id&&!!win.profiles[who.id]
        cursorShape:Qt.PointingHandCursor
        onClicked:mouse=>{
            if(mouse.button===Qt.LeftButton){win.openProfile(who.id);return}
            if(who.id===me)return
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
        background:Rectangle {color:surface;radius:15;border.color:line;Snowfall {}}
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
        background:Rectangle {color:surface;radius:18;border.color:line;Snowfall {}}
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
        background:Rectangle {color:surface;radius:18;border.color:line;Snowfall {}}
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
        id:viewer;parent:Overlay.overlay;modal:true;focus:true;padding:0;width:win.width;height:win.height
        property var list:[]
        property int pos:0
        property real zoom:1
        property bool full:false
        property int prior
        readonly property var file:list[pos]||({})
        readonly property bool movie:file.kind==="video"
        readonly property string src:transfers[file.file]?.url||""
        function show(items,i){pos=i;list=items;zoom=1;open();galleryStage.forceActiveFocus()}
        function step(d){pos=(pos+list.length+d)%list.length;zoom=1;galleryStage.forceActiveFocus()}
        function expand(){if(!full){prior=win.visibility;win.showFullScreen()}else win.visibility=prior;full=!full}
        onClosed:{player.stop();if(full)expand();list=[]}
        background:Rectangle {color:Qt.alpha(Qt.darker(dark?surface:ink,2),.93)}
        contentItem:FocusScope {
            id:galleryStage;focus:true
            Keys.priority:Keys.BeforeItem
            Keys.onLeftPressed:viewer.step(-1)
            Keys.onRightPressed:viewer.step(1)
            Keys.onEscapePressed:viewer.close()
            MouseArea {anchors.fill:parent;onClicked:viewer.close()}
            Flickable {
                id:pan;anchors.fill:parent;anchors.margins:viewer.full?0:60;clip:true
                contentWidth:width*viewer.zoom;contentHeight:height*viewer.zoom
                boundsBehavior:Flickable.StopAtBounds
                Image {id:photo;visible:!viewer.movie;width:pan.contentWidth;height:pan.contentHeight
                    source:visible?viewer.src:"";asynchronous:true;fillMode:Image.PreserveAspectFit;autoTransform:true}
                VideoOutput {id:movieView;visible:viewer.movie;width:pan.width;height:pan.height}
                MouseArea {width:pan.contentWidth;height:pan.contentHeight
                    onWheel:e=>{if(!viewer.movie)viewer.zoom=Math.max(1,Math.min(6,viewer.zoom+Math.sign(e.angleDelta.y)*.25))}
                    onClicked:m=>{
                        if(viewer.movie){
                            const rect=movieView.contentRect
                            if(m.x<rect.x||m.x>rect.x+rect.width||m.y<rect.y||m.y>rect.y+rect.height)viewer.close()
                            else player.playing?player.pause():player.play()
                        }else if(Math.abs(m.x-width/2)>photo.paintedWidth/2||Math.abs(m.y-height/2)>photo.paintedHeight/2)viewer.close()
                    }
                }
            }
            LabelText {anchors.centerIn:parent;visible:!viewer.src;text:transfers[viewer.file.file]?.state==="removed"?"Вложение удалено":"Загрузка…";color:accent}
            MediaPlayer {id:player;source:viewer.movie?(transfers[viewer.file.file]?.url||""):"";autoPlay:true;videoOutput:movieView
                audioOutput:AudioOutput {id:soundtrack;volume:volumeSlider.value}
                onErrorOccurred:if(viewer.visible&&viewer.movie){viewer.close();notice="Ошибка воспроизведения"}}
            ToolIcon {anchors.right:parent.right;anchors.margins:10;anchors.top:parent.top;glyph:"\uf659";hint:"Закрыть";onClicked:viewer.close()}
            ToolIcon {visible:viewer.list.length>1;anchors.verticalCenter:parent.verticalCenter;glyph:"\uf284";hint:"Предыдущее вложение";onClicked:viewer.step(-1)}
            ToolIcon {visible:viewer.list.length>1;anchors.verticalCenter:parent.verticalCenter;anchors.right:parent.right;glyph:"\uf285";hint:"Следующее вложение";onClicked:viewer.step(1)}
            RowLayout {
                anchors.bottom:parent.bottom;anchors.horizontalCenter:parent.horizontalCenter;anchors.bottomMargin:9;width:viewer.movie?parent.width-64:implicitWidth
                ToolIcon {visible:viewer.movie;glyph:player.playing?"\uf4c3":"\uf4f4";hint:player.playing?"Пауза":"Воспроизвести";onClicked:player.playing?player.pause():player.play()}
                Level {visible:viewer.movie;Layout.fillWidth:true;to:Math.max(1,player.duration);value:player.position;onMoved:player.position=value}
                ToolIcon {visible:viewer.movie;glyph:soundtrack.muted?"\uf60c":"\uf610";hint:soundtrack.muted?"Включить звук":"Отключить звук";onClicked:soundtrack.muted=!soundtrack.muted}
                Level {id:volumeSlider;visible:viewer.movie;Layout.preferredWidth:110;from:0;to:1;value:master.value/100}
                Action {visible:viewer.movie;text:player.playbackRate+"×";onClicked:player.playbackRate=player.playbackRate>=2?.5:player.playbackRate+.25}
                ToolIcon {visible:viewer.movie;glyph:viewer.full?"\uf3de":"\uf3df";hint:viewer.full?"Свернуть":"На весь экран";onClicked:viewer.expand()}
                ToolIcon {visible:!viewer.movie;glyph:"\uf62d";hint:"Уменьшить";enabled:viewer.zoom>1;onClicked:viewer.zoom=Math.max(1,viewer.zoom-.5)}
                Action {visible:!viewer.movie;text:viewer.pos+1+" / "+viewer.list.length+"    "+Math.round(viewer.zoom*100)+"%";onClicked:viewer.zoom=1}
                ToolIcon {visible:!viewer.movie;glyph:"\uf62c";hint:"Увеличить";enabled:viewer.zoom<6;onClicked:viewer.zoom=Math.min(6,viewer.zoom+.5)}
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
            Snowfall {}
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
                    Action {symbol:"\uf64d";text:"Создать сервер";implicitHeight:31;Layout.fillWidth:true;main:!adminPanel.room;onClicked:{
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
            Snowfall {}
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
            background:Rectangle {radius:16;color:surface;border.color:line;Snowfall {}}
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
        background:Rectangle {color:surface;radius:16;border.color:line;Snowfall {}}
        contentItem:Item {
            ColumnLayout {
                id:settingsNav;anchors.left:parent.left;anchors.top:parent.top;anchors.bottom:parent.bottom;width:176;spacing:7
                LabelText {text:"Настройки";font.bold:true;font.pixelSize:22;Layout.bottomMargin:12}
                Repeater {
                    model:connected?["Звук","Аккаунт","Горячие клавиши","Оверлей","Уведомления","Сигналы","Оформление","Загрузки"].concat(admin?["Модерация"]:[]):["Звук","Горячие клавиши","Оверлей","Уведомления","Сигналы","Оформление"]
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
                    RowLayout {
                        Action {text:"Выбрать баннер";onClicked:{
                            const r=hub.selectImage(true,true)
                            if(r.data)hub.send({op:"userBanner",text:r.data})
                            else if(r.error)profileInfo=r.error
                        }}
                        Action {text:"Сбросить баннер";onClicked:hub.send({op:"userBanner",text:""})}
                        Action {text:"Профиль";onClicked:win.openProfile(win.me)}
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
                                LabelText {anchors.centerIn:parent;visible:parent.chosen;text:"\uf633";font.family:bootstrap.name;color:dark?"#231d30":"#ffffff"}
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
                    visible:soundDialog.tab==="Загрузки";spacing:12
                    LabelText {text:"Вложения сохраняются в Загрузки / Remote Downloads"}
                    Action {text:"Открыть папку";onClicked:hub.openDownloads()}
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
