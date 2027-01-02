import QtQuick

QtObject {
    id:pager
    required property ListModel rows
    property bool older:false
    property bool newer:false
    property int sequence:0
    property bool busy:false
    property string around:""
    signal requested(var packet)
    signal expired()
    signal searchDue()

    readonly property Timer timeout:Timer {
        interval:12000
        onTriggered:{pager.reset();pager.expired()}
    }
    readonly property Timer delay:Timer {
        interval:260
        onTriggered:{pager.busy=false;pager.searchDue()}
    }
    function reset(){
        ++sequence
        busy=false
        around=""
        delay.stop()
        timeout.stop()
    }
    function scheduleSearch(){
        reset()
        busy=true
        delay.restart()
    }
    function request(room,direction,mid,searching,query,sender){
        if(direction&&(!rows.count||busy))return
        delay.stop()
        const packet={op:"history",seq:++sequence,serverId:room}
        if(direction==="before")packet.before=rows.get(0).mid
        if(direction==="after")packet.after=rows.get(rows.count-1).mid
        if(searching){packet.query=query;packet.sender=sender}
        around=mid
        if(mid)packet.around=mid
        busy=true
        timeout.restart()
        requested(packet)
    }
    function accept(seq){
        if(seq!==sequence)return false
        busy=false
        timeout.stop()
        return true
    }
}
