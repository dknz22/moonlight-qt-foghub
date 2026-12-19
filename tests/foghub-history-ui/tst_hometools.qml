import QtQuick 2.9
import QtQuick.Controls 2.2
import QtTest 1.2

Item {
    id: harness
    width: 1150; height: 80
    QtObject {
        id: account
        property string state: "signedOut"
        property string userName: "player"
        property int balanceKopecks: 3440
    }
    TestCase {
        name: "HomeAccount"
        when: windowShown
        function test_accountAndTabs_data() {
            return [{tag:"wide", width:1100}, {tag:"compact", width:530}, {tag:"small", width:240}]
        }
        function test_accountAndTabs(data) {
            account.state = "signedOut"
            account.balanceKopecks = 3440
            var component = Qt.createComponent("../../app/gui/FogHubHomeTools.qml")
            verify(component.status === Component.Ready, component.errorString())
            var bar = createTemporaryObject(component, harness, {account:account, width:data.width, height:50})
            var profile = findChild(bar, "homeAccount")
            var home = findChild(bar, "homeTab")
            var games = findChild(bar, "fogHubTab0")
            var computers = findChild(bar, "fogHubTab1")
            compare(bar.currentButton, home)
            verify(!findChild(bar, "homeCatalog"))
            var selected = -1
            bar.tabRequested.connect(function(tab) { selected = tab })
            compare(profile.Accessible.name, "Sign in")
            home.forceActiveFocus()
            keyClick(Qt.Key_Right)
            tryCompare(games, "activeFocus", true)
            keyClick(Qt.Key_Return)
            compare(selected, 0)
            keyClick(Qt.Key_Right)
            tryCompare(computers, "activeFocus", true)
            keyClick(Qt.Key_Return)
            compare(selected, 1)
            account.state = "signedIn"
            verify(profile.Accessible.name.includes("player"))
            verify(profile.Accessible.name.includes("34"))
            account.balanceKopecks = 3500
            verify(profile.Accessible.name.includes("35"))
            if (data.width > 500) mouseClick(profile)
            else {
                keyClick(Qt.Key_Right)
                tryCompare(profile, "activeFocus", true)
                keyClick(Qt.Key_Return)
            }
            compare(selected, 2)
            verify(computers.mapToItem(bar, computers.width, 0).x <= profile.x)
            verify(profile.x + profile.width <= bar.width + 1)
            mouseClick(home)
            compare(selected, -1)
            account.state = "signedOut"
            compare(profile.Accessible.name, "Sign in")
        }
    }
}
