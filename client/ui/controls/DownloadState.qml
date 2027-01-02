import QtQuick

QtObject {
    id: state
    required property var file
    property int revision: 0
    readonly property var job: {
        const version = revision
        return file && file.file && hub ? hub.downloadStatus(file) : ({})
    }
    readonly property Connections updates: Connections {
        target: hub
        function onDownloadChanged(id, item) {
            if (state.file && state.file.file === id) ++state.revision
        }
    }
}
