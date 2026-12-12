import QtQuick 2.9
import QtQuick.Controls 2.2
import "FogHubApi.js" as Api

Row {
    id: tags
    property var record
    property int iconSize: 20
    property bool gameScope: false
    readonly property var features: {
        if (!record) return []
        var items = [{ icon: record.microphone === true ? "../res/foghub_mic.svg" : "",
                       label: qsTr("FH microphone") }]
        if (gameScope) {
            items.push({ icon: Api.launcherIcon(record.launcher), label: record.launcher || "" })
            // Launcher type alone never implies cloud saves.
            items.push({ icon: record.fhCloud === true ? "../res/foghub_cloud.svg" : "", label: qsTr("FH Cloud") })
        }
        items.push({ icon: record.bookingEnabled === true ? "../res/foghub_calendar.svg" : "",
                     label: qsTr("Booking supported") })
        return items
    }
    spacing: 6
    Repeater {
        model: tags.features
        Image {
            objectName: "pcTag" + index
            visible: !!modelData.icon
            source: modelData.icon
            width: tags.iconSize
            height: width
            sourceSize.width: tags.iconSize
            sourceSize.height: tags.iconSize
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.NoButton
                ToolTip.visible: containsMouse
                ToolTip.delay: 350
                ToolTip.text: modelData.label
            }
        }
    }
}
