import QtQuick 2.9
import QtTest 1.2
import FogHubRentalTerms 1.0 as Backend
import "../../app/gui" as Client

Item {
    width: 410
    height: 720
    readonly property string computerName: "Local test PC"
    Backend.FogHubVoice {
        id: voiceControl
        property int requests: 0
        function pasteLink() { requests++ }
        function retry() { state = "connecting" }
    }
    Client.FogHubMicTray { id: tray }

    TestCase {
        name: "MicTray"
        when: windowShown
        function test_explicitPaste() {
            var toggle = findChild(tray, "trayToggle")
            var paste = findChild(tray, "trayPasteLink")
            verify(!voiceControl.armed)
            verify(!paste.visible)
            mouseClick(toggle)
            verify(voiceControl.armed)
            voiceControl.state = "noLink"
            tryCompare(paste, "visible", true)
            compare(voiceControl.requests, 0)
            paste.forceActiveFocus(Qt.TabFocusReason)
            keyClick(Qt.Key_Return)
            compare(voiceControl.requests, 1)
            voiceControl.state = "live"
            tryCompare(paste, "visible", false)
            compare(tray.statusText, "Sending voice")
            voiceControl.state = "silent"
            verify(tray.statusText.indexOf("No input signal") >= 0)
            verify(!paste.visible)
            voiceControl.configure("gain", 0)
            compare(tray.statusText, "Microphone volume is set to zero.")
            voiceControl.configure("gain", 100)
            voiceControl.state = "waiting"
            verify(tray.statusText.indexOf("Hold F") >= 0)
            toggle.forceActiveFocus(Qt.TabFocusReason)
            keyClick(Qt.Key_Return)
            verify(!voiceControl.armed)
        }
    }
}
