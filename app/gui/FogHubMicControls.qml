import QtQuick 2.9
import QtQuick.Window 2.2
import QtQuick.Controls 2.2
import QtQuick.Controls.Material 2.2
import QtQuick.Layouts 1.3

ColumnLayout {
    id: panel
    property var voice
    property Flickable viewport
    Connections {
        target: panel.Window.window
        function onActiveFocusItemChanged() {
            var item = panel.Window.window.activeFocusItem
            var scroll = panel.viewport
            if (!item || !scroll || !panel.visible) return
            var ancestor = item
            while (ancestor && ancestor !== scroll.contentItem) ancestor = ancestor.parent
            if (!ancestor) return
            var top = item.mapToItem(scroll.contentItem, 0, 0).y
            if (top < scroll.contentY) scroll.contentY = Math.max(0, top - 4)
            else if (top + item.height > scroll.contentY + scroll.height)
                scroll.contentY = Math.min(scroll.contentHeight - scroll.height, top + item.height + 4 - scroll.height)
        }
    }
    property bool tray: false
    property alias firstControl: device
    readonly property var options: voice.options
    readonly property bool failure: ["off", "live", "connecting", "test", "silent", "waiting", "retrying"].indexOf(voice.state) < 0
    readonly property bool quiet: voice.state === "silent"
    readonly property string status: {
        switch (voice.state) {
        case "off": return qsTr("Microphone off")
        case "test": return qsTr("Local test · Speak into the microphone")
        case "connecting": return qsTr("Connecting…")
        case "live": return qsTr("Sending voice")
        case "silent": return options.gain === 0 ? qsTr("Microphone volume is set to zero.") :
                              qsTr("No input signal. Check the selected device and the mute button on your microphone.")
        case "retrying": return qsTr("Reconnecting…")
        case "waiting": return qsTr("Hold F%1 to talk").arg(options.talk)
        case "device": return qsTr("Check the input device and microphone permissions.")
        case "mode": return qsTr("This PC does not accept microphone audio.")
        case "network": return qsTr("Cannot reach the microphone server.")
        case "media": return qsTr("Signed in, but the audio connection failed. Try reconnecting.")
        case "noLink": return qsTr("FogHub did not send a microphone link. Copy it from your active rental and paste it here.")
        case "invalid": return qsTr("Invalid link. Copy the full microphone link for this rental.")
        case "auth": return qsTr("Microphone access denied. Paste a fresh link for this rental.")
        case "version":
        case "legacy": return qsTr("Incompatible EchoWarp version.")
        case "missing": return qsTr("Microphone component missing.")
        default: return qsTr("Microphone disconnected.")
        }
    }
    spacing: 10
    Material.theme: Material.Dark
    Material.accent: "#83EACE"
    Material.background: "#282B31"
    Text {
        Layout.fillWidth: true
        text: qsTr("Input device")
        color: "#BCBEC5"
        font.pixelSize: 14
    }
    RowLayout {
        Layout.fillWidth: true
        ComboBox {
            id: device
            objectName: "micDevice"
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.preferredWidth: 100
            textRole: "name"
            model: [{id:"", name: qsTr("System default")}].concat(panel.voice.devices)
            currentIndex: {
                for (var i = 0; i < model.length; ++i)
                    if (model[i].id === panel.options.device) return i
                return -1
            }
            displayText: currentIndex < 0 ? qsTr("Device unavailable") : currentText
            Accessible.name: qsTr("Input device")
            onActivated: function(index) { panel.voice.configure("device", model[index].id) }
            Keys.onReturnPressed: popup.open()
            Keys.onEnterPressed: popup.open()
        }
        FogHubButton {
            text: "↻"
            implicitWidth: 42
            Accessible.name: qsTr("Refresh devices")
            onClicked: panel.voice.refresh()
        }
    }
    ProgressBar {
        objectName: "micMeter"
        Layout.fillWidth: true
        value: panel.voice.level / 100
        Accessible.name: qsTr("Input level")
    }
    Text {
        visible: !panel.tray && (panel.voice.testing || panel.failure)
        Layout.fillWidth: true
        text: panel.status
        color: panel.failure ? "#FF958D" : panel.quiet ? "#FFD18A" : "#83EACE"
        wrapMode: Text.Wrap
    }
    FogHubButton {
        objectName: "micTest"
        visible: !panel.tray
        Layout.fillWidth: true
        marked: true
        text: panel.voice.testing ? qsTr("Stop test") : qsTr("Test microphone locally")
        onClicked: panel.voice.test(!panel.voice.testing)
    }
    RowLayout {
        Layout.fillWidth: true
        Text { text: qsTr("Volume"); color: "white"; font.pixelSize: 15 }
        Slider {
            objectName: "micGain"
            Layout.fillWidth: true
            Layout.minimumWidth: 10
            from: 0; to: 150; stepSize: 1
            value: panel.options.gain
            Accessible.name: qsTr("Volume")
            onMoved: panel.voice.configure("gain", Math.round(value))
        }
        Text { text: panel.options.gain + " %"; color: "#83EACE"; font.pixelSize: 15 }
    }
    Switch {
        objectName: "micDenoise"
        Layout.fillWidth: true
        text: qsTr("Noise suppression")
        checked: panel.options.denoise
        onToggled: panel.voice.configure("denoise", checked)
        Keys.onReturnPressed: panel.voice.configure("denoise", !checked)
        Keys.onEnterPressed: panel.voice.configure("denoise", !checked)
    }
    Switch {
        objectName: "micPtt"
        Layout.fillWidth: true
        text: qsTr("Push to talk")
        checked: panel.options.ptt
        onToggled: panel.voice.configure("ptt", checked)
        Keys.onReturnPressed: panel.voice.configure("ptt", !checked)
        Keys.onEnterPressed: panel.voice.configure("ptt", !checked)
    }
    Repeater {
        model: ["toggle", "talk"]
        RowLayout {
            readonly property string shortcut: modelData
            visible: shortcut === "toggle" || panel.options.ptt
            Layout.fillWidth: true
            Text {
                id: label
                Layout.fillWidth: true
                color: "#BCBEC5"
                text: parent.shortcut === "toggle" ? qsTr("Toggle microphone") : qsTr("Hold to talk")
                wrapMode: Text.Wrap
            }
            ComboBox {
                objectName: "micKey_" + parent.shortcut
                Layout.preferredWidth: 105
                model: ["F1","F2","F3","F4","F5","F6","F7","F8","F9","F10","F11","F12"]
                currentIndex: panel.options[parent.shortcut] - 1
                Accessible.name: label.text
                onActivated: function(index) { panel.voice.configure(parent.shortcut, index + 1) }
                Keys.onReturnPressed: popup.open()
                Keys.onEnterPressed: popup.open()
            }
        }
    }
    Text {
        Layout.fillWidth: true
        color: "#BCBEC5"
        font.pixelSize: 13
        wrapMode: Text.Wrap
        text: qsTr("Shortcuts also reach the game. Choose unused keys.")
    }
}
