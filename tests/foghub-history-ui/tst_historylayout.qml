import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Window 2.2
import QtTest 1.2
import FogHubAccount 1.0 as Accounts

Item {
    id: harness
    width: 1300
    height: 630

    StackView {
        id: stackView
        anchors.fill: parent
    }

    TestCase {
        name: "HistoryLayout"
        when: windowShown

        function test_sessionsResizeAndRefresh() {
            harness.Window.window.width = harness.width = 1300
            var page = stackView.push(Qt.resolvedUrl("../../app/gui/FogHubHistory.qml"),
                                      { account: Accounts.FogHubAccount })
            tryCompare(stackView, "busy", false)
            var list = findChild(page, "historyList")
            verify(!!list)
            var heading = findChild(list.currentItem, "historyColumns")
            tryCompare(heading, "visible", true)
            verify(list.width > 1000)
            var pc = findChild(list.currentItem, "historyComputer")
            var time = findChild(list.currentItem, "historyStart")
            var status = findChild(list.currentItem, "historyTableStatus")
            var cost = findChild(list.currentItem, "historyCost")
            var subtitle = findChild(list.currentItem, "historySubtitle")
            waitForRendering(time)
            compare(pc.text, "Library PC")
            compare(subtitle.text, "Test game")
            compare(time.text, "10:00:00")
            compare(cost.text, "12 ₽")
            var x = function(item) { return item.mapToItem(list, 0, 0).x }
            verify(x(pc) + pc.width <= x(time))
            verify(x(time) + time.width <= x(status))
            verify(x(status) + status.width <= x(cost))
            fuzzyCompare(x(heading.children[1]), x(time), 2)
            fuzzyCompare(x(heading.children[2]), x(status), 2)
            fuzzyCompare(x(heading.children[3]), x(cost), 2)

            var refresh = findChild(page, "historyRefresh")
            var api = findChild(page, "historyStub")
            list.currentIndex = 14
            list.positionViewAtIndex(12, ListView.Beginning)
            var y = list.contentY
            var loads = api.pageLoads
            mouseClick(refresh)
            compare(api.pageLoads, loads + 1)
            compare(list.currentIndex, 14)
            fuzzyCompare(list.contentY, y, 2)

            harness.Window.window.width = harness.width = 360
            list.currentIndex = 0
            list.positionViewAtBeginning()
            tryCompare(findChild(list.currentItem, "historyColumns"), "visible", false)
            tryCompare(findChild(list.currentItem, "historySubtitle"), "text", "Test game · 10:00:00")
            refresh.forceActiveFocus(Qt.TabFocusReason)
            keyClick(Qt.Key_Return)
            compare(api.pageLoads, loads + 2)
            keyClick(Qt.Key_Down)
            tryCompare(list, "activeFocus", true)
            keyClick(Qt.Key_Down)
            compare(list.currentIndex, 1)
            tryVerify(function() { return list.currentItem.width <= page.width })

            var record = api.rows[0]
            api.suppliedRows = [
                record, Object.assign({}, record, { id: 499 }),
                Object.assign({}, record, { id: 498, date_start: "05.12.2026 18:02:36",
                                            game_id: 0, game_name: "", income_gamer: 0 })
            ]
            page.applyFilters({})
            verify(!!page.displayedRows[0].heading)
            compare(page.displayedRows[1].heading, "")
            verify(!!page.displayedRows[2].heading)
            verify(page.displayedRows[0].heading !== page.displayedRows[2].heading)
            harness.Window.window.width = harness.width = 1300
            list.currentIndex = 2
            tryCompare(findChild(list.currentItem, "historyColumns"), "visible", true)
            compare(findChild(list.currentItem, "historySubtitle").visible, false)
            compare(findChild(list.currentItem, "historyStart").text, "18:02:36")
            compare(findChild(list.currentItem, "historyCost").text, "0 ₽")
        }
    }
}
