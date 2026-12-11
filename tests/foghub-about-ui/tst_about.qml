import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Window 2.2
import QtTest 1.2
import FogHubAccount 1.0 as Accounts
import "../../app/gui/FogHubApi.js" as Catalog

Item {
    id: harness
    width: 900; height: 630
    StackView {
        id: navigation
        anchors.fill: parent
        Keys.onEscapePressed: pop()
        Keys.onBackPressed: pop()
    }
    QtObject {
        id: stackView
        function push(path, options) {
            return navigation.push(Qt.resolvedUrl("../../app/gui/" + path.split("/").pop()), options || {})
        }
    }
    TestCase {
        name: "AboutRoute"
        when: windowShown
        property var originalRequest
        function init() {
            originalRequest = Catalog.request
            Catalog.request = function(kind, params, callback) {
                callback(null, {items:[],regions:[],total:0,more:false})
                return {abort:function(){}}
            }
        }
        function cleanup() {
            navigation.clear(StackView.Immediate)
            Accounts.FogHubAccount.state = "signedOut"
            Catalog.request = originalRequest
        }
        function test_route_data() {
            return [{tag:"wide-games-guest",width:900,tab:0,signedIn:false},
                    {tag:"narrow-computers-guest",width:360,tab:1,signedIn:false},
                    {tag:"narrow-profile",width:360,tab:2,signedIn:true}]
        }
        function test_route(data) {
            harness.Window.window.width = harness.width = data.width
            harness.Window.window.height = harness.height = data.width === 360 ? 445 : 630
            Accounts.FogHubAccount.state = data.signedIn ? "signedIn" : "signedOut"
            var shell = stackView.push("FogHubTabs.qml", {currentTab:data.tab})
            tryVerify(function(){return !!shell.currentPage && !navigation.busy})
            verify(!findChild(shell,"fogHubAbout"))
            var tab = findChild(shell,"fogHubTab"+data.tab)
            tab.forceActiveFocus(Qt.TabFocusReason)
            var key = data.tab === 2 ? Qt.Key_Right : Qt.Key_Left
            keyClick(key)
            var selected = data.tab === 1 ? 0 : data.tab
            tryCompare(shell,"currentTab",selected)
            var target = data.tab === 0 ? "fogHubNavBack" : "fogHubTab" + selected
            tryCompare(findChild(shell, target), "activeFocus", true)
            if (data.tab === 0) {
                keyClick(Qt.Key_Right)
                tryCompare(tab, "activeFocus", true)
                keyClick(Qt.Key_Down)
                tryCompare(shell.currentPage.entryFocus, "activeFocus", true)
                keyClick(Qt.Key_Up)
                tryCompare(tab, "activeFocus", true)
            }
        }
        function test_about_data() {
            return [{tag:"wide-mouse",width:900,mouse:true},
                    {tag:"narrow-keyboard",width:360,mouse:false}]
        }
        function test_about(data) {
            harness.Window.window.width = harness.width = data.width
            harness.Window.window.height = harness.height = data.width === 360 ? 445 : 630
            var page = stackView.push("FogHubAbout.qml")
            var upstream = findChild(page,"aboutUpstream"), fork = findChild(page,"aboutFork")
            tryCompare(upstream,"activeFocus",true)
            var version = findChild(page,"aboutVersion")
            verify(version.visible)
            compare(version.text,"Version 1.2.3-foghub-test")
            verify(typeof urlCapture !== "undefined","The native test runner installs the local HTTPS handler")
            var count = urlCapture.urls.length
            if (data.mouse) { mouseClick(upstream); mouseClick(fork) }
            else {
                keyClick(Qt.Key_Return)
                keyClick(Qt.Key_Down)
                tryCompare(fork,"activeFocus",true)
                keyClick(Qt.Key_Return)
            }
            compare(urlCapture.urls.length,count + 2)
            compare(urlCapture.urls[count],"https://github.com/moonlight-stream/moonlight-qt")
            compare(urlCapture.urls[count + 1],"https://github.com/dknz22/moonlight-qt-foghub")
            verify(!findChild(page,"aboutLinkError").visible)
        }
    }
}
