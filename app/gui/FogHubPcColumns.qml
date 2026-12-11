import QtQuick 2.9

Item {
    id: columns
    property var record: null
    property string status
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
        readonly property real available: Math.max(0, width - spacing * 6)
        Item {
            width: Math.floor(cells.available * 0.21)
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
                Text {
                    width: parent.width
                    text: columns.header ? qsTr("Computer") : columns.record.name
                    textFormat: Text.PlainText
                    font.pixelSize: columns.header ? 14 : 16
                    font.weight: Font.DemiBold
                    color: "#FFFFFF"
                    elide: Text.ElideRight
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
            // Region, GPU, CPU, ping, rating and right-aligned hourly rate.
            model: [0.14, 0.20, 0.18, 0.09, 0.09, 0.09]
            Text {
                objectName: "pcColumn" + index
                anchors.verticalCenter: parent.verticalCenter
                width: Math.floor(cells.available * modelData)
                text: columns.header ? columns.labels[index] : columns.values[index]
                textFormat: Text.PlainText
                font.pixelSize: !columns.header && index === 5 ? 17 : 14
                font.weight: columns.header || index === 5 ? Font.DemiBold : Font.Normal
                color: "#FFFFFF"
                horizontalAlignment: index === 5 ? Text.AlignRight : Text.AlignLeft
                elide: Text.ElideRight
            }
        }
    }
}
