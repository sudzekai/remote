import QtQuick
import QtQuick.Controls.Basic
import QtQuick.Layouts

Level {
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
