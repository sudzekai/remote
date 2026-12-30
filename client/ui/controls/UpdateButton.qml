import QtQuick
import QtQuick.Controls.Basic

RemoteButton {
    main:updates.available!==""
    text:main?"Обновление":"Версия "+updates.version
    onClicked:updateDialog.open()
}
