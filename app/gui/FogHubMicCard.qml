import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Controls.Material 2.2
import QtQuick.Layouts 1.3

Rectangle {
    id: card
    property var voice
    property alias toggle: toggle
    property alias settings: settings
    property Item below
    property Item above
    signal reveal()
    color: "#282B31"
    radius: 10
    implicitHeight: body.implicitHeight + 26
    ColumnLayout {
        id: body
        width: parent.width - 32
        anchors.centerIn: parent
        spacing: 5
        RowLayout {
            Layout.fillWidth: true
            Image { source: "../res/foghub_mic.svg"; sourceSize.width: 24; sourceSize.height: 24 }
            Text {
                Layout.fillWidth: true
                text: qsTr("Microphone in game")
                font.pixelSize: 18; font.weight: Font.DemiBold
                color: "white"
                wrapMode: Text.Wrap
            }
            Switch {
                id: toggle
                objectName: "rentalMic"
                checked: card.voice.armed
                Accessible.name: qsTr("Microphone in game")
                onToggled: card.voice.armed = checked
                onActiveFocusChanged: if (activeFocus) card.reveal()
                Keys.onReturnPressed: card.voice.armed = !checked
                Keys.onEnterPressed: card.voice.armed = !checked
                KeyNavigation.up: card.above
                KeyNavigation.down: settings
                KeyNavigation.right: settings
                background: Rectangle { radius: 6; color: "transparent"; border.width: parent.activeFocus ? 2 : 0; border.color: "#83EACE" }
            }
        }
        Text {
            Layout.fillWidth: true
            text: qsTr("Your voice is sent only during streaming. You can mute it from the system tray.")
            wrapMode: Text.Wrap
            color: "#BCBEC5"; font.pixelSize: 14
        }
        FogHubButton {
            id: settings
            objectName: "micSettings"
            Layout.maximumWidth: body.width
            Layout.topMargin: 5
            text: qsTr("Microphone settings")
            marked: true
            onActiveFocusChanged: if (activeFocus) card.reveal()
            KeyNavigation.up: toggle
            KeyNavigation.left: toggle
            KeyNavigation.down: card.below
            onClicked: dialog.open()
        }
    }
    Popup {
        id: dialog
        objectName: "micDialog"
        parent: Overlay.overlay
        anchors.centerIn: parent
        modal: true
        focus: true
        padding: 18
        width: Math.min(456, parent ? parent.width - 16 : 456)
        height: Math.min(parent ? parent.height - 16 : 700, contents.implicitHeight + 36)
        Material.theme: Material.Dark
        Material.accent: "#83EACE"
        background: Rectangle { radius: 12; color: "#1B1D22"; border.color: "#50545C" }
        Overlay.modal: Rectangle { color: "#99000000" }
        onOpened: {
            card.voice.refresh()
            scroll.contentY = 0
            controls.firstControl.forceActiveFocus(Qt.TabFocusReason)
        }
        onClosed: {
            card.voice.test(false)
            if (settings.visible) settings.forceActiveFocus(Qt.TabFocusReason)
        }
        contentItem: ColumnLayout {
            id: contents
            spacing: 12
            Keys.onBackPressed: dialog.close()
            Text {
                Layout.fillWidth: true
                text: qsTr("Microphone settings")
                color: "white"; font.pixelSize: 22; font.bold: true
                wrapMode: Text.Wrap
            }
            Flickable {
                id: scroll
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredHeight: controls.implicitHeight
                clip: true
                contentHeight: controls.implicitHeight
                contentWidth: width
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}
                FogHubMicControls {
                    id: controls
                    voice: card.voice
                    viewport: scroll
                    width: scroll.width - 10
                }
            }
            FogHubButton {
                objectName: "micDone"
                Layout.fillWidth: true
                text: qsTr("Done")
                accent: true
                onClicked: dialog.close()
            }
        }
    }
}
