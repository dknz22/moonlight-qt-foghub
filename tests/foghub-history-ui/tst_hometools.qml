import QtQuick 2.9
import QtQuick.Controls 2.2
import QtTest 1.2

Item {
    id: harness
    width: 900; height: 80
    QtObject {
        id: account
        property string state: "signedOut"
        property string userName: "player"
        property int balanceKopecks: 3440
    }
    TestCase {
        name: "HomeAccount"
        when: windowShown
        function test_accountAndCatalog_data() {
            return [{tag:"wide", width:760}, {tag:"compact", width:240}]
        }
        function test_accountAndCatalog(data) {
            account.state = "signedOut"
            account.balanceKopecks = 3440
            var component = Qt.createComponent("../../app/gui/FogHubHomeTools.qml")
            verify(component.status === Component.Ready, component.errorString())
            var bar = createTemporaryObject(component, harness, {account:account, width:data.width, height:50})
            var profile = findChild(bar, "homeAccount")
            var catalog = findChild(bar, "homeCatalog")
            var selected = -1
            bar.tabRequested.connect(function(tab) { selected = tab })
            compare(profile.Accessible.name, "Sign in")
            catalog.forceActiveFocus()
            keyClick(Qt.Key_Return)
            compare(selected, 0)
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
            account.state = "signedOut"
            compare(profile.Accessible.name, "Sign in")
        }
    }
}
