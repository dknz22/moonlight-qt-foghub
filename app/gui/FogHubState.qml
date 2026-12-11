import QtQuick 2.9
import QtQuick.Controls 2.2

Column {
    id: state
    property bool busy: false
    property bool failed: false
    property bool more: false
    property string message
    property alias action: action
    signal requested()
    spacing: 10
    BusyIndicator {
        visible: state.busy
        running: visible
        anchors.horizontalCenter: parent.horizontalCenter
        width: 32; height: 32
        Accessible.name: qsTr("Loading")
    }
    Text {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        visible: text.length > 0
        text: state.failed ? qsTr("Couldn’t load the catalog.") : (state.busy ? "" : state.message)
        color: state.failed ? "#FF958D" : "#BCBEC5"
        font.pixelSize: 15
        wrapMode: Text.Wrap
    }
    FogHubButton {
        id: action
        anchors.horizontalCenter: parent.horizontalCenter
        visible: !state.busy && (state.failed || state.more)
        text: state.failed ? qsTr("Retry") : qsTr("Load more")
        onClicked: state.requested()
    }
}
