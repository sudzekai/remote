import QtQuick
import Remote.Chat 1.0
import QtQuick.Effects
import QtMultimedia
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "../controls"

Rectangle {
    id: stage
    property alias messages: messages
    property alias composer: composer
    property alias searchWords: searchWords
    property alias bySender: bySender
    property alias hideTools: hideTools
    Layout.fillWidth:true;Layout.fillHeight:true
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
        anchors.fill:parent;anchors.margins:videoFull?0:win.inset;spacing:win.gap
        RowLayout {
            visible:!videoFull;spacing:9;Layout.preferredHeight:39
            LabelText {font.family:bootstrap.name;font.pixelSize:22;color:accent;text:voiceSpace?"\uf413":"\uf249"}
            LabelText {text:voiceSpace?win.voiceTitle(win.voiceId):win.chatTitle(win.activeId);font.pixelSize:20;font.bold:true;Layout.fillWidth:true}
            RemoteButton {visible:voiceSpace;text:"В чат";onClicked:backToChat()}
            RemoteButton {visible:voiceSpace;text:expanded?"Показать панели":"Скрыть панели";onClicked:expanded=!expanded}
            ToolIcon {visible:!voiceSpace;glyph:"\uf52a";active:searching;hint:"Поиск сообщений";onClicked:{searching=!searching;if(searching)searchWords.forceActiveFocus()}}
        }
        RowLayout {
            visible:searching&&!voiceSpace
            Field {id:searchWords;maximumLength:512;onTextChanged:win.queryChanged();placeholderText:"Слова целиком"}
            Field {id:bySender;maximumLength:80;onTextChanged:win.queryChanged();placeholderText:"@логин или имя"}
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
            LabelText {anchors.centerIn:parent;visible:screenView.n===0;text:"Здесь пока никого нет";color:win.dim}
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
                    readonly property bool both:!!modelData.camera&&!!modelData.screen
                    readonly property bool overlayVisible:chosen&&screen&&both&&win.cameraOverlayOn&&win.watchingVideo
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
                    Cover {anchors.fill:parent;anchors.margins:4;visible:tile.screen&&!tile.chosen;mediaSource:shots["V"+tile.uid]?.blur||"";smooth:true;opacity:0.6}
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
                        id:picture;objectName:tile.chosen?"mainVideo":"";anchors.fill:parent;anchors.margins:videoFull?0:4;visible:!!tile.stream
                        fillMode:VideoOutput.PreserveAspectFit
                        function bindVideo(){hub.detachSink(videoSink);clearOutput();if(watching&&tile.stream)hub.attach(tile.stream,videoSink)}
                        readonly property bool watching:visible&&win.watchingVideo
                        Component.onCompleted:bindVideo()
                        Timer {id:rebind;interval:0;onTriggered:picture.bindVideo()}
                        onWatchingChanged:rebind.restart()
                        Component.onDestruction:if(hub)hub.detachSink(videoSink)
                        Connections {target:tile;function onStreamChanged(){rebind.restart()}}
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
                    Loader {
                        anchors.fill:picture
                        active:tile.overlayVisible
                        sourceComponent:CameraOverlay {
                            stream:"C"+tile.uid
                            viewRect:picture.contentRect
                            onInteracted:hideTools.restart()
                        }
                    }
                    Row {
                        id:videoActions
                        anchors.right:parent.right;anchors.top:parent.top;anchors.margins:8;spacing:6
                        visible:tile.both&&(!videoFull||hideTools.running||actionHover.hovered)
                        HoverHandler {id:actionHover}
                        ToolIcon {
                            objectName:tile.chosen?"overlayToggle":""
                            visible:tile.chosen&&tile.screen
                            glyph:win.cameraOverlayOn?"\uf340":"\uf341"
                            hint:win.cameraOverlayOn?"Скрыть камеру":"Показать камеру"
                            onClicked:{win.updateCameraLayout({hidden:win.cameraOverlayOn});hideTools.restart()}
                        }
                        ToolIcon {
                            objectName:tile.chosen?"switchFeed":""
                            glyph:tile.screen?"\uf21c":"\uf301";hint:tile.screen?"Переключиться на камеру":"Демонстрация экрана"
                            onClicked:{win.switchFeed(tile.uid,tile.screen);hideTools.restart()}
                        }
                    }
                    RowLayout {
                        anchors.bottom:parent.bottom;anchors.right:parent.right;anchors.margins:10
                        visible:tile.chosen&&tile.uid!==me&&(tile.screen||videoFull)&&(!videoFull||hideTools.running||gain.pressed)
                        Rectangle {
                            visible:tile.screen;implicitWidth:180;implicitHeight:38;radius:10;color:surface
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
            ToolIcon {glyph:"\uf21c";enabled:!cameraLocked;active:cameraOn;hint:"Камера";onClicked:win.toggleCamera()}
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
                    win.browse(distance>0)
                    event.accepted=true
                }
            }
            ToolIcon {
                parent:messages;z:20
                anchors.right:parent.right;anchors.bottom:parent.bottom;anchors.margins:14
                visible:messages.visible&&(win.newer||(!messages.atYEnd&&messages.contentHeight>messages.height))
                glyph:"\uf128";size:21;implicitWidth:42;implicitHeight:42;active:true
                hint:"К последним сообщениям"
                onClicked:win.latest()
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
            onMovementEnded:{if(atYBeginning)win.browse(true);else if(atYEnd)win.browse(false)}
            onVisibleChanged:if(visible&&followEnd.running)Qt.callLater(scrollToLatest)
            LabelText { anchors.centerIn:parent;visible:!historyModel.count&&!pageBusy;color:win.dim;text:searching?"Ничего не найдено":"Сообщений пока нет" }
            delegate:RowLayout {
                id:messageRow
                onHeightChanged:if(followEnd.running)Qt.callLater(messages.scrollToLatest)
                onYChanged:if(followEnd.running&&index===messages.count-1)Qt.callLater(messages.scrollToLatest)
                readonly property var items:JSON.parse(model.attachmentsJSON||"[]")
                readonly property var album:items.filter(f=>win.media(f))
                visible:true
                readonly property bool compact:model.grouped&&!win.searching
                height:visible?implicitHeight+(compact?2+win.density*2:win.gap+3):0
                ToolTip.visible:rowHover.hovered
                ToolTip.delay:550
                ToolTip.text:Qt.formatDateTime(new Date(model.timestamp),"dd.MM.yyyy hh:mm:ss")
                width:messages.width;spacing:win.gap-1
                HoverHandler {id:rowHover}
                Item {
                    Layout.preferredWidth:36;Layout.preferredHeight:messageRow.compact?0:36;Layout.alignment:Qt.AlignTop
                    Photo {visible:!messageRow.compact;uid:model.uid;nick:author;anchors.fill:parent;MemberClick {who:win.profiles[model.uid]||({})}}
                }
                ColumnLayout {
                    Layout.fillWidth:true;Layout.minimumWidth:0;spacing:3
                    RowLayout {
                        Layout.fillWidth:true;spacing:9;z:2
                        Layout.maximumHeight:messageRow.compact?0:implicitHeight
                        LabelText {
                            visible:!messageRow.compact
                            text:(model.uid==="admin"?"♛  ":"")+author;color:win.jumped===model.mid?accent:nickColor(model.uid);font.weight:Font.DemiBold
                            Layout.maximumWidth:Math.max(60,messageRow.width-205)
                            MemberClick {who:win.profiles[model.uid]||({})}
                        }
                        LabelText {visible:!!win.jumped&&win.jumped===model.mid;text:"\uf132";font.family:bootstrap.name;color:accent}
                        LabelText {visible:!messageRow.compact;text:whenText;font.pixelSize:12;color:win.dim}
                        Item {Layout.fillWidth:true}
                        ToolIcon {
                            visible:!!model.mid&&!textLocked&&(!messageRow.compact||rowHover.hovered)
                            opacity:rowHover.hovered||hovered||visualFocus?1:0
                            implicitHeight:28;size:16;glyph:"\uf51f";hint:"Ответить"
                            onClicked:{win.replying=model.mid;composer.forceActiveFocus()}
                        }
                        ToolIcon {
                            id:removeMessage;visible:!!model.mid&&(own||admin)&&(!messageRow.compact||rowHover.hovered)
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
                            text:parent.quote?parent.quote.author+"   "+parent.quote.body:"Показать исходное сообщение";color:win.dim;font.pixelSize:13}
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
                    LabelText {visible:model.removed;text:"Вложение удалено";color:win.dim;font.italic:true}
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
                    Cover {anchors.fill:parent;posterId:card.movie?card.job.id||"":"";localVideo:card.movie?card.job.url||"":"";mediaSource:card.movie?stillImage:card.picture&&card.job.state!=="preparing"?card.job.url||"":""}
                    Ring {anchors.centerIn:parent;kind:card.job.kind||"";filename:card.job.name||"";job:card.job
                        visible:!card.picture||card.job.state!=="ready"}
                    LabelText {anchors.bottom:parent.bottom;anchors.bottomMargin:7;x:5;width:parent.width-10;horizontalAlignment:Text.AlignHCenter
                        visible:!card.movie&&!card.picture;text:card.job.name||"";font.pixelSize:11;elide:Text.ElideMiddle}
                    RemoteButton {visible:card.picture;anchors.bottom:parent.bottom;width:parent.width;height:24;padding:1;enabled:card.job.state!=="preparing"
                        symbol:card.job.original?"":"\uf633";text:card.job.original?"Оригинал":"Сжать";onClicked:hub.draftAction(card.job.id,"toggle")}
                    ToolIcon {anchors.left:parent.left;visible:["active","queued","waiting","paused"].includes(card.job.state)
                        readonly property bool paused:card.job.state==="paused"
                        glyph:paused?"\uf4f4":"\uf4c3";hint:paused?"Продолжить":"Приостановить";implicitWidth:26;implicitHeight:26
                        onClicked:hub.draftAction(card.job.id,paused?"resume":"pause")}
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
            delegate:RemoteButton {
                width:ListView.view.width;implicitHeight:42;leftPadding:12;rightPadding:12;topPadding:7;bottomPadding:7
                contentItem:RowLayout {
                    spacing:10
                    Photo {uid:modelData.id;nick:modelData.name;Layout.preferredWidth:24;Layout.preferredHeight:24}
                    LabelText {text:modelData.name;font.weight:Font.DemiBold;Layout.maximumWidth:messages.width*0.48}
                    LabelText {text:"@"+modelData.id;color:win.dim;Layout.fillWidth:true}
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
            LabelText {text:parent.quote?"Ответ для "+parent.quote.author+"   "+parent.quote.body:"Показать исходное сообщение"
                Layout.fillWidth:true;Layout.minimumWidth:0;color:accent;font.pixelSize:13;MouseArea {anchors.fill:parent;onClicked:win.jumpTo(win.replying)}}
            ToolIcon {glyph:"\uf659";hint:"Отменить ответ";implicitHeight:27;size:15;onClicked:replying=""}
        }
        RowLayout {
            visible:!voiceSpace;spacing:8
            ToolIcon {visible:!!composer.text||!!replying||drafts.length>0;enabled:!sending;glyph:"\uf5de";danger:true;hint:"Очистить черновик";onClicked:win.clearDraft()}
            ToolIcon {glyph:"\uf4b3";implicitHeight:46;size:26;reinforced:true;enabled:!sending&&!textLocked;hint:"Вложить файл до "+attachmentLimit+" МБ";onClicked:hub.sendFile()}
            ScrollView {
                Layout.fillWidth:true;Layout.minimumWidth:0;Layout.preferredHeight:Math.max(46,Math.min(136,composer.contentHeight+24))
                clip:true;ScrollBar.horizontal.policy:ScrollBar.AlwaysOff
                TextArea { id:composer;enabled:!textLocked&&!sending;placeholderText:textLocked?"Отправка ограничена · "+restrictionText(restriction(me,"text")):"Сообщение"
                wrapMode:TextEdit.Wrap;selectByMouse:true;font.pixelSize:15
                color:ink;selectionColor:win.brandColor;placeholderTextColor:win.dim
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
                    if(win.draftGuard)return
                    win.persistDraft()
                    if(!connected||!text.trim()){stopTyping();return}
                    if(!typing){typing=true;hub.send({op:"typing",value:true});refreshTyping.start()}
                    pauseTyping.restart()
                }
                onActiveFocusChanged:if(!activeFocus)stopTyping()
                function submit(){
                    if((!text.trim()&&!drafts.length)||!canPost)return
                    if(Array.from(text.trim()).length>2000){notice="В сообщении больше 2000 символов";return}
                    stopTyping()
                    sending=true
                    hub.send({op:"chat",text:text,reply:replying,files:drafts.map(f=>f.key),ack:true})
                }
                }
            }
            ToolIcon {glyph:"\uf6b9";size:21;hint:"Отправить";enabled:canPost;active:true;implicitHeight:46;onClicked:composer.submit() }
        }
    }
}
