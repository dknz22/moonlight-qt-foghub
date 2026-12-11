import QtQuick 2.9
import QtQuick.Layouts 1.3
import FogHubHistory 1.0 as Backend

Rectangle {
    id: card
    objectName: "recentSessionsCard"
    property var account
    property var formatter
    property alias historyButton: allHistory
    signal historyRequested()
    readonly property bool compact: width < 540
    readonly property int inset: width < 400 ? 14 : 20
    readonly property var sessions: history.listError ? [] : history.rows.slice(0, 3)
    implicitHeight: content.implicitHeight + 2 * inset
    color: "#282B31"
    radius: 10

    Backend.FogHubHistory { id: history; account: card.account || null }
    function refresh() {
        if (visible && account && account.state === "signedIn") history.loadPage(1, {})
    }
    onAccountChanged: Qt.callLater(refresh)
    onVisibleChanged: if (visible) Qt.callLater(refresh)

    ColumnLayout {
        id: content
        x: card.inset
        y: card.inset
        width: Math.max(0, card.width - 2 * card.inset)
        spacing: 0
        RowLayout {
            Layout.fillWidth: true
            Layout.bottomMargin: 8
            spacing: 8
            Text {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: qsTr("Recent sessions")
                font.pixelSize: card.compact ? 20 : 23
                font.weight: Font.Bold
                color: "#FFFFFF"
                wrapMode: Text.Wrap
            }
            FogHubButton {
                id: allHistory
                objectName: "profileAllHistory"
                text: qsTr("All history")
                implicitWidth: contentItem.implicitWidth + 16
                contentItem: Text {
                    text: allHistory.text + "  ›"
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                    color: "#83EACE"
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                onClicked: card.historyRequested()
            }
        }
        Rectangle { Layout.fillWidth: true; height: 1; color: "#41454D" }
        Repeater {
            model: card.sessions
            ColumnLayout {
                id: line
                Layout.fillWidth: true
                spacing: 0
                readonly property var stamp: card.formatter.operationDate(modelData.date_start, true)
                GridLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 12
                    Layout.bottomMargin: 12
                    Layout.leftMargin: 4
                    Layout.rightMargin: 4
                    columnSpacing: 10
                    rowSpacing: 3
                    Text {
                        objectName: "recentSessionName" + index
                        Layout.row: 0
                        Layout.column: 0
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.preferredWidth: content.width * 0.29
                        text: card.formatter.computerName(modelData)
                        textFormat: Text.PlainText
                        font.pixelSize: 17
                        font.weight: Font.DemiBold
                        color: "#FFFFFF"
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.row: card.compact ? 1 : 0
                        Layout.column: card.compact ? 0 : 1
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.preferredWidth: content.width * 0.31
                        text: [line.stamp.heading, line.stamp.time].filter(Boolean).join(", ")
                        textFormat: Text.PlainText
                        font.pixelSize: 14
                        color: "#BCBEC5"
                        wrapMode: Text.Wrap
                    }
                    Text {
                        Layout.row: card.compact ? 1 : 0
                        Layout.column: card.compact ? 1 : 2
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.preferredWidth: content.width * 0.21
                        text: card.formatter.sessionStatus(modelData)
                        textFormat: Text.PlainText
                        font.pixelSize: 14
                        color: modelData.status === 1 ? "#83EACE" : "#BCBEC5"
                        horizontalAlignment: card.compact ? Text.AlignRight : Text.AlignLeft
                        wrapMode: Text.Wrap
                    }
                    Text {
                        Layout.row: 0
                        Layout.column: card.compact ? 1 : 3
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        text: card.formatter.sessionCost(modelData)
                        font.pixelSize: 16
                        font.weight: Font.DemiBold
                        color: "#FFFFFF"
                        horizontalAlignment: Text.AlignRight
                        wrapMode: Text.Wrap
                    }
                }
                Rectangle {
                    Layout.fillWidth: true
                    visible: index < card.sessions.length - 1
                    height: 1
                    color: "#41454D"
                }
            }
        }
        Text {
            objectName: "recentSessionsNotice"
            Layout.fillWidth: true
            Layout.topMargin: 12
            visible: !card.sessions.length
            text: history.listError && card.formatter ? card.formatter.historyError(history.listError) :
                  history.listBusy || history.currentPage === 0 ? qsTr("Loading sessions…") :
                  qsTr("Your FogHub sessions will appear here.")
            font.pixelSize: 15
            color: history.listError ? "#FF958D" : "#BCBEC5"
            wrapMode: Text.Wrap
        }
    }
}
