import QtQuick
import Remote.Chat 1.0
import QtQuick.Effects
import QtMultimedia
import QtQuick.Controls.Basic
import QtQuick.Layouts
import "ui/controls"
import "ui/dialogs"
import "ui/pages"
import "ui/panels"

ApplicationWindow {
    id: win;objectName:"mainRoom"
    readonly property alias serverList: loginPage.serverList
    readonly property alias roomField: loginPage.roomField
    readonly property alias address: loginPage.address
    readonly property alias tls: loginPage.tls
    readonly property alias login: loginPage.login
    readonly property alias inviteInput: loginPage.inviteInput
    readonly property alias displayName: loginPage.displayName
    readonly property alias password: loginPage.password
    readonly property alias remember: loginPage.remember
    readonly property alias messages: stage.messages
    readonly property alias composer: stage.composer
    readonly property alias searchWords: stage.searchWords
    readonly property alias bySender: stage.bySender
    readonly property alias hideTools: stage.hideTools
    readonly property alias device: soundDialog.device
    readonly property alias outputPicker: soundDialog.outputPicker
    readonly property alias master: soundDialog.master
    readonly property alias staffLogin: soundDialog.staffLogin
    readonly property alias staffName: soundDialog.staffName
    readonly property alias staffPassword: soundDialog.staffPassword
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
    property string callSecurity:"waiting"
    function toggleJoin(showRoom=false){
        if(!joined){
            if(voicePeople.length){
                encryptionDialog.showRoom=showRoom
                encryptionDialog.open()
                return
            }
            if(!hub.useCallCode(hub.newCallCode()))return
        }
        applyJoin()
        if(joined)notice="Звонок защищён. Нажмите E2EE, чтобы поделиться кодом."
    }
    function applyJoin(){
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
        if(!joined)toggleJoin(true)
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
            const live=voiceSpace&&!adminPanel.visible&&win.visible&&win.visibility!==Window.Minimized
                ? rules.liveFeeds(voicePeople,me,focused,videoFull,showCamera) : []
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
    Connections {target:win;function onVisibilityChanged(){watchDelay.restart()}}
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
    onJoinedChanged:{if(!joined){callSecurity="waiting";encryptionDialog.close();speakers=[];backToChat()}syncFeeds()}
    onPeopleChanged:syncFeeds()
    function enlarge(key){
        if(videoFull){setVideoFull(false);return}
        focusFeed=key;setVideoFull(true)
    }
    CameraDialog { id: camDialog }
    property var resumeState:null
    property int retryAttempt:0
    property int retrySeconds:0
    property var sessionRows:[]
    function restoreVoice(){
        const previous=resumeState
        if(!previous)return
        resumeState=null
        reconnectDialog.close()
        if(!previous.joined||voiceLocked)return
        joined=hub.join(true,previous.deaf)
        if(!joined)return
        deaf=previous.deaf
        if(!deaf)updateMic(previous.mic)
        restoreView(previous)
    }
    function restoreView(previous){
        voiceSpace=previous.view
        showCamera=previous.cameras
        if(people.some(p=>p.id===previous.focused&&p.voice))focused=previous.focused
        if(feeds.includes(previous.feed)){
            focusFeed=previous.feed
            if(previous.full)setVideoFull(true)
        }
        watchDelay.restart()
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
    VoiceOverlay { id: voiceOverlay }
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
    ShareDialog { id: shareDialog }
    title: "Remote  /  " + (connected ? serverName : "Подключение")
    ReportsDialog { id: reportsDialog }
    UpdateDialog { id: updateDialog }
    font.family: "Segoe UI"
    property bool connected: false
    property bool busy: false
    property bool registerMode: false
    property bool admin: false
    property bool creator:false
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
    property var bans: []
    function toggleCamera(){if(cameraOn)hub.stopCamera();else camDialog.chooseCamera()}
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
    property bool sending:false
    readonly property bool canPost:!sending&&!textLocked&&drafts.every(f=>f.state==="ready")
    function bytes(n){return (n>=1048576?(n/1048576).toFixed(1)+" МБ":Math.ceil(n/1024)+" КБ").replace(".",",")}
    function media(f){return !f.removed&&(f.kind==="image"||f.kind==="video")}
    MediaMenu { id: mediaMenu }
    function storageConfig(m){
        viewer.close();mediaMenu.close()
        depth=m.storage?.Depth||150;attachmentLimit=m.storage?.MaxMB||100
        historyModel.clear()
        for(const msg of (m.history||[]))addMessage(msg)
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
        servers=a;hub.save(a)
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
    ServerDrawer { id: serverDrawer }
    RemoveConfirm { id: removeConfirm }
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
    function scopeOf(s){return rules.accountScope(s?.sid||"",s?.room||"")}
    function matchingEntry(){
        const s=servers[selected]
        return s&&s.addr===address.text.trim()&&(s.tls||"")===tls.text.trim()&&(s.room||"")===roomField.text.trim()?s:null
    }
    function persist(m){
        const result=rules.resolveServer(servers,selected,address.text,tls.text,roomField.text,m)
        selected=result.selected
        roomField.text=result.servers[selected].room||""
        saveList(result.servers)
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
    MessageToast { id: toast }
    function addMessage(m,live=false) {
        const mine=m.id===me
        const follow=!live||mine||messages.atYEnd||followEnd.running
        if(live&&mine)searching=false
        if(live&&!mine){
            const tag=hub.mentionsMe(m.text||"",chatMembers,me)
            if(alerts===2||(alerts===1&&tag))toast.present(m,tag)
            if(audioAlerts===2||(audioAlerts===1&&tag))hub.messageSound(tag)
        }
        const files=hub.messageFiles(m)
        historyModel.append({attachmentsJSON:JSON.stringify(files),rawText:(m.text||"")+" "+files.map(f=>f.filename).join(" "),removed:!!m.removed,mid:m.mid||"",uid:m.id,author:m.name,replyId:m.reply||"",sourceText:m.text||"",whenText:Qt.formatTime(new Date(m.time),"hh:mm"),own:m.id===me})
        if(historyModel.count>depth)historyModel.remove(0)
        if(follow)scrollDown()
    }
    Connections {
        id:roomEvents;target: hub
        function onDisplaysChanged(){displayOptions=hub.displays();voiceOverlay.place()}
        function onMediaFailed(){
            if(joined)hub.recoverMedia()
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
            if(resumeState||!joined||soundDialog.visible||adminPanel.visible||captureKey>=0)return
            if(index===0&&!deaf)toggleMic()
            if(index===1)toggleDeaf()
        }
        function onDraftsChanged(items){drafts=items}
        function onDownloadChanged(id,item){transfers=Object.assign({},transfers,{[id]:item})}
        function onLatency(ms){ping=ms}
        function onSnapshot(key,image,blur){if(feeds.includes(key)){let map=Object.assign({},shots);map[key]={image:image,blur:blur};shots=map}}
        function onNote(text){notice=text}
        function onStats(text){metrics=text}
        function onEnded(){presenting=false;metrics=""}
        function onCameraEnded(){cameraOn=false}
        function onCallSecurity(state){callSecurity=state}
        function onReconnecting(attempt,delay){
            encryptionDialog.close()
            if(!resumeState){
                resumeState={joined:joined,mic:micOn,deaf:deaf,view:voiceSpace,focused:focused,
                             feed:focusFeed,full:videoFull,cameras:showCamera}
                joined=false;micOn=false;deaf=false;presenting=false;cameraOn=false
                shareDialog.close();camDialog.close();viewer.close();soundDialog.close()
                sessionsDialog.close();serverDrawer.close();sending=false;typists=[];ping=-1
                composer.stopTyping()
            }
            retryAttempt=attempt;retrySeconds=delay
            reconnectDialog.open()
        }
        function onOffline(why){
            encryptionDialog.close()
            reconnectDialog.close();sessionsDialog.close();sessionRows=[];resumeState=null;accountRevision++
            toast.hide();replying="";jumped="";followEnd.stop()
            typists=[];composer.stopTyping();joined=false;deaf=false;micOn=false;presenting=false;notice="";shareDialog.close();camDialog.close();cameraOn=false
            win.setVideoFull(false)
            mini.close();mini.cover="";callStats={};sentCounts={};liveSeconds=0;busy=false;connected=false;offlineNames=[];soundDialog.close();expanded=false;error=why;admin=false
            limits={};issuedCode="";moderationInfo="";staffPassword.clear();staffLogin.clear();staffName.clear()
            limitDialog.close();deleteDialog.close();registration="open"
            mediaMenu.close();transfers={};sending=false;ping=-1;previewQueue=[];searching=false;searchWords.clear();bySender.clear();historyModel.clear();people=[];bans=[];avatars={};roomIcon="";roomBanner="";profileInfo="";serverDrawer.close();viewer.close();composer.clear();creator=false;memberMenu.close()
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
                if(resumeState)restoreVoice()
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
            case "sessions":sessionRows=m.items||[];break
            case "welcome":
                if(m.restored){avatars={};bans=[];people=[];offlineNames=[];limits={};roomBanner="";roomIcon=""}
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
                offlineNames=m.offlineMembers||[]
                const self=people.find(p=>p.id===me)
                admin=!!self?.admin;creator=!!self?.creator
                if(!admin){if(soundDialog.tab==="Модерация")soundDialog.tab="Звук";memberMenu.close();bans=[]}
                serverName=m.name
                registration=m.mode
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
            case "voiceDenied":if(joined)toggleJoin();notice=m.text;break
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
        servers=hub.saved()
        const last=servers.findIndex(s=>s.last)
        choose(last>=0?last:servers.length?0:-1)
        if(last>=0&&servers[last].autoLogin&&savedLogin)Qt.callLater(()=>{if(selected===last&&savedLogin)enter()})
    }
    LoginPage { id: loginPage }
    RowLayout {
        anchors.fill:parent;anchors.margins:expanded?0:14;spacing:12;visible:connected
        VoicePanel { id: voicePanel }
        RoomPage { id: stage }
        MembersPanel { id: membersPanel }
    }
    FormatMenu { id: formatMenu }
    ProfileCard { id: mini }
    MemberMenu { id: memberMenu }
    LimitDialog { id: limitDialog }
    DeleteDialog { id: deleteDialog }
    MediaViewer { id: viewer }
    AdminPanel { id: adminPanel }
    SettingsDialog { id: soundDialog }
    Popup {
        id:encryptionDialog
        property bool showRoom:false
        modal:true;focus:true;anchors.centerIn:Overlay.overlay;width:460;padding:22
        onOpened:if(!joined)codeInput.forceActiveFocus()
        onClosed:{codeInput.clear();showRoom=false}
        background:Rectangle {radius:16;color:win.surface;border.color:win.line}
        contentItem:ColumnLayout {
            spacing:14
            LabelText {text:"Сквозное шифрование";font.bold:true;font.pixelSize:21}
            LabelText {
                Layout.fillWidth:true;wrapMode:Text.Wrap;color:win.dim
                text:joined?"Передайте код участникам через другой защищённый канал. Не отправляйте его в чат Remote.":"Вставьте код звонка из 32 символов. Попросите участника нажать E2EE и передать код через другой защищённый канал."
            }
            Field {
                id:codeInput;visible:!joined;placeholderText:"Код звонка";echoMode:TextInput.Password
                inputMethodHints:Qt.ImhSensitiveData|Qt.ImhNoPredictiveText
                onAccepted:if(enterCall.enabled)enterCall.clicked()
            }
            RowLayout {
                Layout.fillWidth:true
                RemoteButton {text:joined?"Закрыть":"Отмена";onClicked:encryptionDialog.close()}
                Item {Layout.fillWidth:true}
                RemoteButton {
                    id:enterCall;main:true;highContrast:true
                    text:joined?"Скопировать код":"Подключиться"
                    enabled:joined||/^[a-fA-F0-9]{32}$/.test(codeInput.text.trim())
                    onClicked:{
                        if(joined){
                            hub.copyCallCode()
                            notice="Код скопирован на 60 секунд"
                        }else if(!voiceLocked&&hub.useCallCode(codeInput.text)){
                            applyJoin()
                            if(joined&&encryptionDialog.showRoom)openVoice()
                        }
                        encryptionDialog.close()
                    }
                }
            }
        }
    }
    Popup {
        id:reconnectDialog;modal:true;focus:true;closePolicy:Popup.NoAutoClose
        anchors.centerIn:Overlay.overlay;width:420;padding:24
        background:Rectangle {radius:16;color:win.surface;border.color:win.line}
        Timer {running:reconnectDialog.visible&&retrySeconds>0;interval:1000;repeat:true;onTriggered:retrySeconds--}
        contentItem:ColumnLayout {
            spacing:14
            LabelText {text:"Восстанавливаем соединение";font.bold:true;font.pixelSize:21}
            LabelText {color:win.dim;text:"Попытка "+retryAttempt+(retrySeconds?" через "+retrySeconds+" с":" · подключение…")}
            LabelText {visible:!!resumeState?.joined;text:"После подключения вы вернётесь в голосовой канал.";wrapMode:Text.Wrap;Layout.fillWidth:true}
            RemoteButton {text:"Отменить";Layout.alignment:Qt.AlignRight;onClicked:hub.closeRoom("Переподключение отменено")}
        }
    }
    Popup {
        id:sessionsDialog;modal:true;focus:true;anchors.centerIn:Overlay.overlay
        padding:22;width:550;height:Math.min(win.height-50,510)
        onOpened:{sessionRows=[];hub.send({op:"sessions"})}
        onClosed:sessionRows=[]
        background:Rectangle {radius:16;color:win.surface;border.color:win.line}
        contentItem:ColumnLayout {
            spacing:12
            LabelText {text:"Сессии аккаунта";font.pixelSize:22;font.bold:true}
            LabelText {text:"Указано время входа или последнего обновления доступа.";color:win.dim}
            ListView {
                Layout.fillWidth:true;Layout.fillHeight:true;clip:true;spacing:6;model:sessionRows
                ScrollBar.vertical:ScrollBar {}
                delegate:Rectangle {
                    required property var modelData
                    color:win.input;radius:10;width:ListView.view.width;height:68
                    RowLayout {
                        anchors.fill:parent;anchors.margins:12
                        ColumnLayout {
                            Layout.fillWidth:true
                            LabelText {text:(modelData.browser?"Браузер":"Windows")+" · "+modelData.id.slice(0,6)+(modelData.current?" · текущая":"");font.bold:true}
                            LabelText {text:Qt.formatDateTime(new Date(modelData.used),"dd.MM.yyyy hh:mm")+"   ·   до "+Qt.formatDateTime(new Date(modelData.expires),"dd.MM.yyyy");color:win.dim}
                        }
                        RemoteButton {visible:!modelData.current;danger:true;text:"Завершить";onClicked:hub.send({op:"revoke",target:modelData.id})}
                    }
                }
                LabelText {visible:!sessionRows.length;anchors.centerIn:parent;color:win.dim;text:"Загружаем список сессий…"}
            }
            RemoteButton {text:"Закрыть";Layout.alignment:Qt.AlignRight;onClicked:sessionsDialog.close()}
        }
    }
}
