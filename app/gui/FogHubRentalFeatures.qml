import QtQuick 2.9
import QtQuick.Layouts 1.3
import "FogHubApi.js" as Api

Rectangle {
    id: panel
    property var record: null
    property bool expanded: false
    property alias toggle: details
    readonly property string modes: Api.displayModes(record)
    readonly property var features: {
        if (!record) return []
        var rows = []
        if (modes) rows.push([qsTr("Display"), modes.split("|").join(" | "), "screen"])
        if (typeof record.microphone === "boolean")
            rows.push([qsTr("Microphone"), record.microphone ? qsTr("Supported") : qsTr("Unavailable"), "mic"])
        if (typeof record.bookingEnabled === "boolean")
            rows.push([qsTr("Booking"), record.bookingEnabled ? qsTr("Available") : qsTr("Unavailable"), "calendar"])
        if (typeof record.freeInstall === "boolean")
            rows.push([qsTr("Game installation"), record.freeInstall ? qsTr("Allowed") : qsTr("Not allowed"), "install"])
        return rows
    }
    readonly property var hardware: {
        if (!record) return []
        var rows = []
        if (record.gpu) rows.push([qsTr("Graphics card"), record.gpu])
        if (record.cpu) rows.push([qsTr("Processor"), record.cpu])
        if (record.ram) rows.push([qsTr("Memory"), qsTr("%1 GB").arg(record.ram)])
        return rows
    }
    visible: features.length > 0 || hardware.length > 0
    implicitHeight: content.implicitHeight + 28
    color: "#282B31"
    radius: 10
    ColumnLayout {
        id: content
        x: 16; y: 14
        width: parent.width - 32
        spacing: 0
        Text {
            visible: panel.features.length > 0
            Layout.bottomMargin: 8
            Layout.fillWidth: true
            text: qsTr("PC features")
            color: "#FFFFFF"
            font.pixelSize: 20
            font.weight: Font.DemiBold
            wrapMode: Text.Wrap
        }
        Repeater {
            model: panel.features
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Rectangle {
                    visible: index > 0
                    Layout.fillWidth: true
                    implicitHeight: 1
                    color: "#50545C"
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 10
                    Layout.bottomMargin: 10
                    spacing: 8
                    Image {
                        Layout.preferredHeight: 20
                        Layout.preferredWidth: 20
                        source: "../res/foghub_" + modelData[2] + ".svg"
                    }
                    Text {
                        Layout.fillWidth: true
                        text: modelData[0]
                        color: "#BCBEC5"
                        font.pixelSize: 15
                        wrapMode: Text.Wrap
                    }
                    ColumnLayout {
                        Layout.maximumWidth: content.width * 0.53
                        spacing: 2
                        Text {
                            objectName: "rentalFeature_" + modelData[2]
                            Layout.fillWidth: true
                            text: modelData[1]
                            textFormat: Text.PlainText
                            horizontalAlignment: Text.AlignRight
                            color: "#FFFFFF"
                            font.pixelSize: 15
                            font.weight: Font.DemiBold
                            wrapMode: Text.Wrap
                        }
                        Text {
                            Layout.fillWidth: true
                            visible: modelData[2] === "screen" && !!panel.record && !!panel.record.virtualDisplay
                            text: qsTr("* Virtual display")
                            horizontalAlignment: Text.AlignRight
                            color: "#BCBEC5"
                            font.pixelSize: 12
                            wrapMode: Text.Wrap
                        }
                    }
                }
            }
        }
        FogHubButton {
            id: details
            objectName: "rentalHardwareToggle"
            visible: panel.hardware.length > 0
            Layout.fillWidth: true
            text: qsTr("PC specifications") + (panel.expanded ? "  ▴" : "  ▾")
            // Accessible.expanded is only available from Qt 6.12.
            Accessible.checkable: true
            Accessible.checked: panel.expanded
            onClicked: panel.expanded = !panel.expanded
        }
        Repeater {
            model: panel.expanded ? panel.hardware : []
            Text {
                Layout.fillWidth: true
                Layout.topMargin: 6
                text: modelData.join(" · ")
                textFormat: Text.PlainText
                color: "#D5EAE7"
                font.pixelSize: 14
                wrapMode: Text.Wrap
            }
        }
    }
}
