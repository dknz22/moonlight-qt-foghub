import QtQuick 2.9
import QtQuick.Window 2.2
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3

Rectangle {
    id: panel
    width: 390
    height: Math.min(700, Screen.desktopAvailableHeight - 24, body.implicitHeight + 36)
    color: "#1B1D22"
    border.color: "#50545C"
    readonly property string statusText: controls.status
    Keys.onEscapePressed: panel.Window.window.hide()
    Flickable {
        id: scroll
        anchors.fill: parent
        anchors.margins: 18
        contentWidth: width
        contentHeight: body.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}
        ColumnLayout {
            id: body
            width: parent.width
            spacing: 12
            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    color: "white"
                    text: qsTr("Microphone in game")
                    font.pixelSize: 21; font.bold: true
                }
                FogHubButton {
                    text: "×"
                    implicitWidth: 40
                    Accessible.name: qsTr("Hide")
                    onClicked: panel.Window.window.hide()
                }
            }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: summary.implicitHeight + 28
                color: voiceControl.state === "live" ? "#10393F" : "#282B31"
                radius: 9
                ColumnLayout {
                    id: summary
                    anchors.centerIn: parent
                    width: parent.width - 30
                    Text {
                        Layout.fillWidth: true
                        text: controls.status
                        font.pixelSize: 17; font.bold: true
                        color: controls.failure ? "#FF958D" : controls.quiet ? "#FFD18A" : "#83EACE"
                        wrapMode: Text.Wrap
                    }
                    Text {
                        Layout.fillWidth: true
                        text: computerName; color: "white"
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                    }
                }
            }
            FogHubButton {
                objectName: "trayToggle"
                Layout.fillWidth: true
                accent: true
                focus: true
                text: voiceControl.armed ? qsTr("Turn microphone off") : qsTr("Turn microphone on")
                onClicked: voiceControl.armed = !voiceControl.armed
            }
            FogHubButton {
                Layout.fillWidth: true
                visible: controls.failure && voiceControl.armed && ["invalid", "noLink", "auth"].indexOf(voiceControl.state) < 0
                text: qsTr("Retry")
                onClicked: voiceControl.retry()
            }
            FogHubButton {
                objectName: "trayPasteLink"
                Layout.fillWidth: true
                visible: controls.failure && voiceControl.armed
                marked: true
                text: qsTr("Paste link and connect")
                onClicked: voiceControl.pasteLink()
            }
            FogHubMicControls { id: controls; Layout.fillWidth: true; voice: voiceControl; tray: true; viewport: scroll }
        }
    }
}
