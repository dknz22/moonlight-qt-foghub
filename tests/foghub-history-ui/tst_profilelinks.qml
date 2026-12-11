import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Window 2.2
import QtTest 1.2
import FogHubAccount 1.0 as Accounts

Item {
    id: harness
    width: 900; height: 630
    StackView { id: browser; anchors.fill: parent }
    Component { id: destination; Item {} }
    QtObject {
        id: stackView
        property string path
        property var options
        function push(url, properties) {
            path = url
            options = properties
            return browser.push(destination)
        }
    }
    TestCase {
        name: "ProfileLinks"
        when: windowShown
        function cleanup() {
            browser.clear(StackView.Immediate)
            Accounts.FogHubAccount.state = "signedIn"
        }
        function test_route_data() {
            return [{tag:"register", mode:"register", signedIn:false, width:900},
                    {tag:"recover", mode:"recover", signedIn:false, width:360},
                    {tag:"profile", mode:"profile", signedIn:true, width:900},
                    {tag:"notifications", mode:"notifications", signedIn:true, width:360}]
        }
        function test_route(data) {
            harness.Window.window.width = harness.width = data.width
            harness.Window.window.height = harness.height = data.width === 900 ? 630 : 544
            Accounts.FogHubAccount.state = data.signedIn ? "signedIn" : "signedOut"
            var profile = browser.push(Qt.resolvedUrl("../../app/gui/FogHubProfile.qml"))
            var link = findChild(profile, "profileLink_" + data.mode)
            verify(!!link && link.visible, data.mode)
            verify(!findChild(profile, data.signedIn ? "profileLink_register" : "profileLink_profile").visible)
            link.forceActiveFocus(Qt.TabFocusReason)
            tryCompare(link,"activeFocus",true)
            waitForRendering(harness)
            if (data.width === 900) mouseClick(link)
            else keyClick(Qt.Key_Return)
            tryCompare(browser, "depth", 2)
            compare(stackView.path, "qrc:/gui/" + (data.signedIn ? "FogHubSettings.qml" : "FogHubAccess.qml"))
            compare(stackView.options.mode, data.mode)
            compare(stackView.options.account, Accounts.FogHubAccount)
            tryCompare(browser,"busy",false)
            browser.pop()
            tryCompare(browser,"busy",false)
            tryCompare(link,"activeFocus",true)
        }
    }
}
