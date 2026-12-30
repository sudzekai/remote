import QtQuick
import QtQuick.Controls.Basic
import "../controls"

Popup {
    id: formatMenu
    parent:Overlay.overlay;modal:true;focus:true;padding:6;width:218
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
