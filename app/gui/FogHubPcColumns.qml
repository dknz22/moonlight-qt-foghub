import QtQuick 2.9
import QtQuick.Controls 2.2
import "FogHubApi.js" as Api

Item {
    id: columns
    property var record: null
    property string status
    property bool gameScope
    property string price
    readonly property bool header: !record
    readonly property var labels: [qsTr("Region"), qsTr("Graphics card"), qsTr("Processor"),
                                   qsTr("Ping"), qsTr("Rating"), qsTr("Price")]
    readonly property var values: record ? [record.region || "", record.gpu || "", record.cpu || "",
        record.ping !== null && record.ping !== undefined ? qsTr("%1 ms").arg(record.ping) : "",
        record.rating !== null && record.rating !== undefined ? "★  " + Number(record.rating).toLocaleString(Qt.locale(), 'f', 1) : "",
        price] : []

    Row {
        id: cells
        anchors.fill: parent
        anchors.leftMargin: 20
        anchors.rightMargin: 64
        spacing: 12
        readonly property real available: Math.max(0, width - spacing * 7 - featureWidth)
        // At the table breakpoint, reserve room for the PC and merchant together.
        readonly property int identityWidth: Math.max(198, Math.floor(available * 0.19))
        readonly property real specsWidth: Math.max(0, available * 0.73 - identityWidth)
        readonly property int featureWidth: columns.gameScope ? 106 : 100
        Item {
            width: cells.identityWidth
            height: parent.height
            Image {
                id: monitor
                visible: !columns.header
                width: 24
                height: 24
                anchors.verticalCenter: parent.verticalCenter
                source: "../res/desktop_windows-48px.svg"
            }
            Column {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.leftMargin: columns.header ? 0 : monitor.width + 12
                anchors.right: parent.right
                spacing: 3
                FogHubPcTitle {
                    width: parent.width
                    objectName: "tablePcTitle"
                    name: columns.header ? qsTr("Computer") : columns.record.name
                    merchant: columns.header ? "" : columns.record.merchant || ""
                    nameSize: columns.header ? 14 : 16
                }
                Row {
                    width: parent.width
                    visible: !columns.header && !!columns.status
                    spacing: 6
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 7; height: 7; radius: 4
                        color: columns.record && columns.record.statusCode === 1 ? "#83EACE" :
                               columns.record && columns.record.statusCode === 5 ? "#F8BF55" : "#BCBEC5"
                    }
                    Text {
                        width: Math.max(0, parent.width - 13)
                        text: columns.status
                        textFormat: Text.PlainText
                        font.pixelSize: 12
                        color: "#BCBEC5"
                        elide: Text.ElideRight
                    }
                }
            }
        }

        Repeater {
            // Reserve the same space for features in every row, including the header.
            model: [1 / 4, 5 / 12, 1 / 3, 0, 0.085, 0.085, 0.10]
            Item {
                id: cell
                readonly property int field: index > 3 ? index - 1 : index
                width: index === 3 ? cells.featureWidth : Math.floor((index < 3 ? cells.specsWidth : cells.available) * modelData)
                height: cells.height
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width
                    spacing: 2
                    Text {
                        objectName: index === 3 ? "pcFeaturesHeader" : "pcColumn" + cell.field
                        visible: index !== 3 || columns.header
                        width: parent.width
                        text: index === 3 ? qsTr("Features") :
                              columns.header ? columns.labels[cell.field] : columns.values[cell.field]
                        textFormat: Text.PlainText
                        font.pixelSize: !columns.header && index === 6 ? 17 : 14
                        font.weight: columns.header || index === 6 ? Font.DemiBold : Font.Normal
                        color: "#FFFFFF"
                        horizontalAlignment: index === 6 ? Text.AlignRight : index === 3 ? Text.AlignHCenter : Text.AlignLeft
                        elide: Text.ElideRight
                    }
                    Loader {
                        active: index === 1 && !columns.header
                        width: parent.width
                        sourceComponent: Text {
                            objectName: "pcModes"
                            text: Api.displayModes(columns.record)
                            textFormat: Text.PlainText
                            color: "#83EACE"
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                acceptedButtons: Qt.NoButton
                                ToolTip.visible: containsMouse && !!parent.text
                                ToolTip.delay: 350
                                ToolTip.text: parent.text + (columns.record && columns.record.virtualDisplay ?
                                                        qsTr(" · * Virtual display") : "")
                            }
                        }
                    }
                }
                Loader {
                    anchors.centerIn: parent
                    active: index === 3 && !columns.header
                    sourceComponent: FogHubPcTags {
                        record: columns.record
                        gameScope: columns.gameScope
                        iconSize: 21
                    }
                }
            }
        }
    }
}
