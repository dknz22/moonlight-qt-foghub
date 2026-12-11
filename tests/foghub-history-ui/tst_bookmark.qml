import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Window 2.2
import QtTest 1.2
import FogHubHistory 1.0 as History
import FogHubAccount 1.0 as Accounts

Item {
    id: harness
    width: 900
    height: 630
    History.FogHubHistory { id: history; account: Accounts.FogHubAccount }
    StackView { id: browser; anchors.fill: parent; Keys.onEscapePressed: pop() }
    QtObject {
        id: stackView
        function push(path, options) {
            return browser.push(Qt.resolvedUrl("../../app/gui/" + path.split("/").pop()), options)
        }
        function pop() { browser.pop() }
    }
    TestCase {
        name: "BookmarkRoute"
        when: windowShown
        function init() {
            Accounts.FogHubAccount.state = "signedIn"
            history.detail = ({})
            history.detailError = ""
            history.deferLoads = false
            history.suppliedRows = [{id: 710, pc_id: 17, pc_name: "Test PC", status: 2}]
        }
        function cleanup() { browser.clear(StackView.Immediate) }
        function item(name) {
            var result = findChild(browser.currentItem, name)
            verify(!!result, name)
            return result
        }
        function test_bookmark_data() {
            return [{tag:"history", width:900, history:true}, {tag:"rental", width:360, history:false}]
        }
        function test_bookmark(data) {
            harness.Window.window.width = harness.width = data.width
            var trigger = data.history ? "historyBookmark" : "rentalBookmark"
            if (data.history)
                stackView.push("FogHubSessionDetail.qml", {history:history, sessionId:710, pcId:17})
            else
                stackView.push("FogHubRentalTerms.qml", {account:Accounts.FogHubAccount, pcId:17, pcName:"Test PC"})
            tryCompare(browser, "busy", false)
            var open = item(trigger)
            tryCompare(open, "visible", true)
            verify(open.enabled)
            harness.update()
            waitForRendering(harness)
            if (data.history) mouseClick(open)
            else { open.forceActiveFocus(); keyClick(Qt.Key_Return) }
            tryCompare(browser, "depth", 2)
            tryCompare(browser, "busy", false)
            compare(browser.currentItem.pcId, 17)
            var field = item("bookmarkNote")
            tryCompare(field, "enabled", true)
            field.insert(0, "Desk 🎮")
            compare(item("bookmarkCount").text, "6 / 200")
            mouseClick(item("bookmarkSave"))
            tryCompare(browser, "depth", 1)
            tryCompare(browser, "busy", false)
            tryCompare(open, "activeFocus", true)
            keyClick(Qt.Key_Return)
            tryCompare(browser, "depth", 2)
            tryCompare(browser, "busy", false)
            tryCompare(item("bookmarkNote"), "text", "Desk 🎮")
            var edit = item("bookmarkNote")
            edit.insert(edit.length, " 2")
            item("bookmarkSave").forceActiveFocus()
            keyClick(Qt.Key_Return)
            tryCompare(browser, "depth", 1)
            tryCompare(browser, "busy", false)
            open.forceActiveFocus()
            keyClick(Qt.Key_Return)
            tryCompare(browser, "depth", 2)
            tryCompare(browser, "busy", false)
            tryCompare(item("bookmarkNote"), "text", "Desk 🎮 2")
            mouseClick(item("bookmarkRemove"))
            tryCompare(browser, "depth", 1)
            tryCompare(browser, "busy", false)
        }
    }
}
