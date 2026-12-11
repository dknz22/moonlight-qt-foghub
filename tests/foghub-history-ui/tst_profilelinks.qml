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
            if (url.endsWith("FogHubSessionDetail.qml") || url.endsWith("FogHubHistory.qml"))
                return browser.push(Qt.resolvedUrl("../../app/gui/" + url.split("/").pop()), properties)
            return browser.push(destination)
        }
        function pop() { return browser.pop() }
        function replace(url, properties) {
            return browser.replace(Qt.resolvedUrl("../../app/gui/" + url.split("/").pop()), properties)
        }
    }
    TestCase {
        name: "ProfileLinks"
        when: windowShown
        function cleanup() {
            browser.clear(StackView.Immediate)
            Accounts.FogHubAccount.state = "signedIn"
        }
        function test_recentSessions_data() {
            return [{tag: "desktop", width: 1440}, {tag: "narrow", width: 360}]
        }
        function test_recentSessions(data) {
            harness.Window.window.width = harness.width = data.width
            var profile = browser.push(Qt.resolvedUrl("../../app/gui/FogHubProfile.qml"))
            var balance = profile.entryFocus
            var preview = findChild(profile, "recentSessionsCard")
            verify(!!preview, "The profile shows recent sessions")
            var history = findChild(preview, "historyStub")
            tryCompare(history, "currentPage", 1)
            compare(history.pageLoads, 1)
            history.suppliedRows = []
            for (var i = 0; i < 4; ++i)
                history.suppliedRows.push({id: 20-i, pc_id: 50+i, pc_name: "Computer " + i,
                                           date_start: "10.12.2026 22:17:30", status: 2, income_gamer: 0})
            history.loadPage(1, {})
            tryVerify(function() { return !!findChild(preview, "recentSessionName2") })
            compare(findChild(preview, "recentSessionName0").text, "Computer 0")
            compare(findChild(preview, "recentSessionName2").text, "Computer 2")
            verify(!findChild(preview, "recentSessionName3"))
            var cardPos = preview.mapToItem(profile, 0, 0)
            var balancePos = balance.mapToItem(profile, 0, 0)
            if (data.width === 1440) {
                compare(cardPos.y, balancePos.y)
                verify(cardPos.x > balancePos.x + balance.width)
            } else {
                compare(cardPos.x, balancePos.x)
                verify(cardPos.y >= balancePos.y + balance.height)
                verify(preview.width <= profile.width)
            }
            balance.forceActiveFocus(Qt.TabFocusReason)
            if (data.width === 1440) {
                keyClick(Qt.Key_Right)
            } else {
                for (var step = 0; step < 5; ++step) keyClick(Qt.Key_Down)
            }
            var historyButton = findChild(preview, "profileAllHistory")
            tryCompare(historyButton, "activeFocus", true)
            if (data.width === 1440) {
                keyClick(Qt.Key_Left)
                tryCompare(balance, "activeFocus", true)
            }
            var notice = findChild(preview, "recentSessionsNotice")
            history.suppliedRows = []
            history.loadPage(1, {})
            tryCompare(notice, "visible", true)
            compare(notice.text, "Your FogHub sessions will appear here.")
            history.listError = "forbidden"
            compare(notice.text, profile.accessDeniedMessage)
        }
        function test_route_data() {
            return [{tag:"register", mode:"register", signedIn:false, width:900},
                    {tag:"recover", mode:"recover", signedIn:false, width:360},
                    {tag:"profile", mode:"profile", signedIn:true, width:900},
                    {tag:"notifications", mode:"notifications", signedIn:true, width:360}]
        }
        function test_openRecent_data() { return test_recentSessions_data() }
        function test_openRecent(data) {
            harness.Window.window.width = harness.width = data.width
            var profile = browser.push(Qt.resolvedUrl("../../app/gui/FogHubProfile.qml"))
            var preview = findChild(profile, "recentSessionsCard")
            tryVerify(function() { return !!findChild(preview, "recentSessionName1") })
            var header = findChild(preview, "profileAllHistory")
            header.forceActiveFocus()
            if (data.width === 1440) {
                mouseClick(findChild(preview, "recentSessionName1"))
            } else {
                keyClick(Qt.Key_Down)
                keyClick(Qt.Key_Down)
                keyClick(Qt.Key_Return)
            }
            tryCompare(browser, "depth", 2)
            var detail = browser.currentItem
            compare(detail.sessionId, 499)
            compare(detail.pcId, 17)
            tryCompare(detail, "ready", true)
            tryCompare(browser, "busy", false)
            browser.pop()
            tryCompare(browser, "busy", false)
            var row = findChild(preview, "recentSessionRow1")
            tryCompare(row, "activeFocus", true)
            keyClick(Qt.Key_Return)
            tryCompare(browser, "busy", false)
            browser.currentItem.showRelated({pc_id: 17})
            tryVerify(function() { return browser.currentItem.filters && browser.currentItem.filters.pc_id === 17 })
            compare(browser.depth, 2)
            tryCompare(browser, "busy", false)
            browser.pop()
            tryCompare(browser, "busy", false)
            tryCompare(row, "activeFocus", true)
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
