import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Controls.Material 2.2

FocusScope {
    id: page
    readonly property bool fogHubPage: true
    readonly property int gutter: width < 640 ? 16 : width < 1440 ? 32 : 48
    readonly property real desktopBodyWidth: Math.max(0, width - gutter * 2)
    readonly property real bodyWidth: Math.min(1400, desktopBodyWidth)
    property Item entryFocus
    readonly property string accessDeniedMessage: qsTr("FogHub denied access to this data.")

    Material.theme: Material.Dark
    Material.accent: "#83EACE"

    Rectangle {
        anchors.fill: parent
        color: "#1B1D22"
        z: -1
    }

    StackView.onActivated: {
        if (entryFocus)
            entryFocus.forceActiveFocus(Qt.TabFocusReason)
    }
    onEntryFocusChanged: {
        if (StackView.status === StackView.Active && activeFocus && entryFocus)
            entryFocus.forceActiveFocus(Qt.TabFocusReason)
    }

    function statusText(pc) {
        if (!pc) return ""
        if (pc.statusCode === 1) return qsTr("Online")
        if (pc.statusCode === 5) return qsTr("Busy")
        return pc.status || ""
    }

    function hourlyRate(pc) {
        if (!pc || pc.price === null || pc.price === undefined) return ""
        return qsTr("%1 ₽/h").arg(Number(pc.price).toLocaleString(Qt.locale(), 'f',
                                                                  pc.price % 1 ? 2 : 0))
    }
}
