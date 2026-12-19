import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Window 2.2
import QtTest 1.2
import "../../app/gui" as Gui
import FogHubAccount 1.0 as Backend
import "../../app/gui/FogHubApi.js" as Api

Item {
    id: harness
    width: 900
    height: 630
    StackView {
        id: browser
        anchors.fill: parent
        Keys.onEscapePressed: pop()
    }
    QtObject {
        id: stackView
        function push(path, options) {
            return browser.push(Qt.resolvedUrl("../../app/gui/" + path.split("/").pop()), options || {})
        }
    }
    Component { id: home; Item {} }
    Component { id: tools; Gui.FogHubHomeTools { height: 60; width: harness.width } }
    TestCase {
        id: test
        name: "GameCatalog"
        when: windowShown
        property var originalRequest
        property var requests
        property var page
        property var grid
        property var catalogModel
        property var search

        function init() {
            requests = []
            originalRequest = Api.request
            Api.request = function(kind, params, done) {
                if (kind === "game") {
                    done(null, {id: params.id, name: "Detail", image: "", description: "Test", favorite: page && page.mode === 12, genre: "", count: 0})
                    return {abort: function() {}}
                }
                if (kind === "pcCatalog") {
                    done(null, {items:[], regions:[]})
                    return {abort: function() {}}
                }
                compare(kind, "games")
                var call = {params: params, reply: done, stopped: false, abort: function() { call.stopped = true }}
                requests.push(call)
                return call
            }
        }
        function cleanup() {
            browser.clear(StackView.Immediate)
            wait(0)
            Backend.FogHubAccount.pendingGameFavorites = []
            Api.request = originalRequest
            Backend.FogHubAccount.state = "signedIn"
        }
        function open(w) {
            harness.Window.window.width = harness.width = w
            harness.Window.window.height = harness.height = 630
            var shell = stackView.push("FogHubTabs.qml")
            tryVerify(function() {return shell.currentPage && requests.length === 1})
            page = shell.currentPage
            grid = findChild(page, "gameGrid")
            catalogModel = findChild(page, "gameCatalog")
            search = findChild(page, "gameSearch")
            verify(grid && catalogModel && search)
            tryCompare(browser, "busy", false)
        }
        function rows(first, count) {
            var list = []
            for (var i = 0; i < count; ++i) {
                var id = first + i
                list.push({id:id, name:"Game " + id, image:"", genre:"", count:2, description:""})
            }
            return list
        }
        function respond(call, items, more) { call.reply(null, {items:items, more:more, total:null}) }
        function last() { return requests[requests.length - 1] }
        function widths() { return [{tag:"wide", w:900}, {tag:"narrow", w:360}] }

        function test_bookmarks_data() { return widths() }
        function test_bookmarks(scenario) {
            open(scenario.w)
            var account = Backend.FogHubAccount
            respond(last(), rows(1, 4), false)
            grid.enter()
            tryVerify(function() { return !!grid.currentItem })
            var mark = grid.currentItem.bookmark
            mouseClick(mark)
            compare(browser.depth, 1)
            compare(account.pendingGameFavorites.length, 1)
            verify(account.gameDesired && !mark.saved)
            mouseClick(mark)
            compare(account.pendingGameFavorites.length, 1)
            account.finishGame(true)
            verify(mark.saved)
            grid.enter()
            keyClick(Qt.Key_F)
            verify(!account.gameDesired)
            account.finishGame(false)
            verify(mark.saved)
            compare(catalogModel.favoriteError, 1)
            mouseClick(findChild(page, "gameMode12"))
            compare(last().params.mode, 12)
            search.text = "Ga"
            tryVerify(function() { return last().params.query === "Ga" })
            respond(last(), rows(1, 2), false)
            grid.enter()
            tryVerify(function() { return grid.currentItem && grid.currentItem.bookmark.saved })
            keyClick(Qt.Key_Menu)
            compare(account.pendingGameFavorites[0], 1)
            account.finishGame(true)
            tryCompare(grid, "count", 1)
            compare(page.idAt(0), 2)
            grid.choose(0)
            tryCompare(browser, "busy", false)
            var detail = findChild(browser.currentItem, "gameBookmark2")
            verify(!!detail)
            detail.forceActiveFocus()
            keyClick(Qt.Key_Return)
            account.finishGame(true)
            verify(!detail.saved)
            compare(grid.count, 0)
            keyClick(Qt.Key_Escape)
            tryCompare(browser, "busy", false)
            compare(search.text, "Ga")
            compare(page.mode, 12)
            var calls = requests.length
            account.state = "signedOut"
            compare(grid.count, 0)
            compare(requests.length, calls)
            verify(page.needsLogin)
        }

        function test_keepThroughHome_data() { return widths() }
        function test_keepThroughHome(scenario) {
            harness.Window.window.width = harness.width = scenario.w
            browser.push(home, {}, StackView.Immediate)
            var bar = createTemporaryObject(tools, harness)
            bar.navigate(browser, 0)
            tryCompare(browser, "busy", false)
            var games = browser.currentItem.currentPage
            games.selectMode(1)
            var field = findChild(games, "gameSearch")
            field.text = "sim"
            tryVerify(function() {return last().params.query === "sim"})
            respond(last(), rows(1, 48), false)
            var list = findChild(games, "gameGrid")
            tryCompare(list, "count", 48)
            list.enter()
            list.currentIndex = 33
            list.positionViewAtIndex(32, GridView.Beginning)
            wait(40)
            var saved = list.capturePosition(games.idAt)
            verify(list.contentY > 0)
            var calls = requests.length
            bar.navigate(browser, -1)
            tryCompare(browser, "busy", false)
            compare(browser.depth, 1)
            bar.navigate(browser, 0)
            tryCompare(browser, "busy", false)
            compare(browser.currentItem.currentPage, games)
            compare(field.text, "sim")
            compare(games.mode, 1)
            compare(list.capturePosition(games.idAt), saved)
            compare(requests.length, calls)
        }
        function test_banner_data() { return widths() }
        function test_banner(scenario) {
            open(scenario.w)
            var games = rows(1, 24)
            var svg = '<svg xmlns="http://www.w3.org/2000/svg" width="231" height="87"><rect width="231" height="87" fill="red"/></svg>'
            games[0].image = "data:image/svg+xml," + encodeURIComponent(svg)
            respond(last(), games, false)
            grid.currentIndex = 0
            tryVerify(function() { return !!grid.currentItem })
            var image = findChild(grid.currentItem, "artworkImage")
            verify(!!image)
            tryCompare(image, "status", Image.Ready)
            compare(image.height, Math.round(image.width * 215 / 460))
            compare(image.fillMode, Image.PreserveAspectFit)
            verify(image.paintedWidth <= image.width + 1 && image.paintedHeight <= image.height + 1)
            fuzzyCompare(image.paintedWidth / image.paintedHeight, 231 / 87, 0.05)
        }

        function test_desktopLayout() {
            open(1920)
            tryCompare(grid, "width", 1824)
            compare(grid.columns, 7)
            harness.Window.window.width = harness.width = 360
            tryCompare(grid, "columns", 2)
        }

        function test_searchFollowsAccount() {
            Backend.FogHubAccount.state = "signedOut"
            open(900)
            search.text = "Grand Theft Auto VI"
            tryVerify(function() { return last().params.query === search.text })
            var guest = last()
            Backend.FogHubAccount.state = "signedIn"
            tryVerify(function() { return last() !== guest })
            verify(guest.stopped)
            compare(last().params.query, "Grand Theft Auto VI")
            respond(last(), [{id:61, name:"Grand Theft Auto VI"}], false)
            respond(guest, [], false)
            compare(grid.count, 1)
            compare(page.idAt(0), 61)
            var personal = last()
            Backend.FogHubAccount.state = "signedOut"
            tryVerify(function() { return last() !== personal })
            compare(grid.count, 0)
            compare(last().params.query, "Grand Theft Auto VI")
        }

        function test_scrollBackAndRefresh_data() { return widths() }
        function test_scrollBackAndRefresh(scenario) {
            open(scenario.w)
            page.selectMode(1)
            search.text = "sim"
            tryVerify(function() {return last().params.query === "sim"})
            compare(last().params.mode, 1)
            respond(last(), rows(1, 24), true)
            wait(40)
            var oldCalls = requests.length
            grid.enter()
            if (scenario.w === 900) {
                keyClick(Qt.Key_End)
            } else {
                for (var i = 0; i < 120 && requests.length === oldCalls; ++i) {
                    mouseWheel(grid, grid.width / 2, grid.height / 2, 0, -180)
                    wait(20)
                }
            }
            tryCompare(catalogModel, "busy", true)
            compare(last().params.page, 2)
            var append = last()
            wait(20)
            compare(last(), append)
            respond(append, rows(24, 25), false) // the provider repeats an ID at its page boundary
            compare(grid.count, 48)
            grid.cancelFlick()
            grid.currentIndex = 33
            grid.positionViewAtIndex(32, GridView.Beginning)
            grid.contentY += 13
            wait(30)
            var saved = grid.capturePosition(page.idAt)
            compare(saved.selectedId, 34)
            var selected = grid.currentItem
            if (scenario.w === 900) mouseClick(selected, 18, 18)
            else keyClick(Qt.Key_Return)
            tryCompare(browser, "depth", 2)
            tryCompare(browser, "busy", false)
            keyClick(Qt.Key_Escape)
            tryCompare(browser, "depth", 1)
            tryCompare(browser, "busy", false)
            compare(grid.count, 48)
            compare(search.text, "sim")
            compare(page.mode, 1)
            compare(grid.capturePosition(page.idAt), saved)
            verify(grid.activeFocus)
            var shell = browser.currentItem
            var callsBeforeTab = requests.length
            shell.currentTab = 1
            tryCompare(page, "visible", false)
            shell.currentTab = 0
            tryCompare(page, "visible", true)
            compare(grid.capturePosition(page.idAt), saved)
            compare(requests.length, callsBeforeTab)

            var refresh = findChild(page, "gameRefresh")
            if (scenario.w === 900) mouseClick(refresh)
            else {
                search.forceActiveFocus()
                search.cursorPosition = search.length
                keyClick(Qt.Key_Right)
                verify(refresh.activeFocus)
                keyClick(Qt.Key_Return)
            }
            compare(last().params.page, 1)
            compare(grid.count, 48)
            var reordered = rows(1, 24)
            var lastPage = rows(25, 24)
            for (var j = 0; j < grid.columns; ++j) {
                var old = reordered[j]
                reordered[j] = lastPage[j]
                lastPage[j] = old
            }
            // Move a whole row ahead of the visible row, retaining both anchors.
            lastPage = lastPage.slice(-grid.columns).concat(lastPage.slice(0, -grid.columns))
            respond(last(), reordered, true)
            compare(grid.count, 48)
            compare(last().params.page, 2)
            respond(last(), lastPage, false)
            wait(40)
            var after = grid.capturePosition(page.idAt)
            compare(after.topId, saved.topId)
            compare(after.offset, saved.offset)
            compare(after.selectedId, saved.selectedId)
        }

        function test_refreshFailureAndStaleResults() {
            open(360)
            respond(last(), rows(1, 24), true)
            grid.enter()
            keyClick(Qt.Key_End)
            tryCompare(catalogModel, "busy", true)
            compare(last().params.page, 2)
            last().reply("network")
            verify(catalogModel.failed)
            var attempts = requests.length
            wait(60)
            compare(requests.length, attempts)
            grid.footerItem.action.forceActiveFocus()
            keyClick(Qt.Key_Return)
            compare(last().params.page, 2)
            respond(last(), rows(25, 24), false)
            var before = grid.capturePosition(page.idAt)
            page.refresh()
            respond(last(), rows(101, 24), true)
            compare(last().params.page, 2)
            last().reply("network")
            compare(grid.count, 48)
            compare(page.idAt(0), 1)
            compare(grid.capturePosition(page.idAt), before)
            catalogModel.retry()
            compare(last().params.page, 1)
            var stale = last()
            search.text = "xy"
            verify(stale.stopped)
            stale.reply(null, {items: rows(999, 2), more:false, total:2})
            wait(350)
            compare(grid.count, 0)
            compare(last(), stale)
            verify(!findChild(grid, "emptyCatalogAction").visible)
            search.text = "new"
            tryVerify(function(){return last().params.query === "new"})
            respond(last(), rows(50, 2), true)
            tryVerify(function(){return last().params.page === 2})
            respond(last(), rows(50, 2), true)
            verify(!catalogModel.more && grid.count === 2)
        }

        function test_refreshWhileReadingAndMissingSelectedGame() {
            open(360)
            respond(last(), rows(1, 24), false)
            grid.enter()
            keyClick(Qt.Key_End)
            compare(page.idAt(grid.currentIndex), 24)
            page.refresh()
            var pending = last()
            keyClick(Qt.Key_Return)
            tryCompare(browser, "depth", 2)
            tryCompare(browser, "busy", false)
            respond(pending, rows(1, 14), false)
            keyClick(Qt.Key_Escape)
            tryCompare(browser, "depth", 1)
            tryCompare(browser, "busy", false)
            compare(grid.count, 14)
            compare(page.idAt(grid.currentIndex), 14)
            verify(grid.activeFocus)
            verify(grid.currentItem.y + grid.cellHeight > grid.contentY && grid.currentItem.y < grid.contentY + grid.height)
        }

        function test_sharedDetailRefreshKeepsPreviousValue() {
            var callback
            Api.request = function(kind, params, receive) {
                compare(kind, "pcCatalog")
                callback = receive
                return {abort:function() {}}
            }
            var component = Qt.createComponent("../../app/gui/FogHubData.qml")
            var snapshot = createTemporaryObject(component, harness, {kind:"pcCatalog"})
            verify(snapshot)
            snapshot.start({id:9})
            callback(null, {items:[{id:10}], regions:[]})
            snapshot.refresh()
            compare(snapshot.value.items[0].id, 10)
            callback("network")
            verify(snapshot.failed)
            compare(snapshot.value.items[0].id, 10)
            snapshot.retry()
            callback(null, {items:[{id:12}], regions:[]})
            compare(snapshot.value.items[0].id, 12)
            verify(!snapshot.failed && !snapshot.busy)
        }

        function test_emptyReset_data() { return widths() }
        function test_emptyReset(scenario) {
            open(scenario.w)
            page.selectMode(4)
            if (scenario.w === 900) search.text = "unknown"
            tryVerify(function(){return last().params.mode === 4 && last().params.query === search.text})
            respond(last(), [], false)
            var reset = findChild(grid, "emptyCatalogAction")
            verify(reset.visible)
            waitForRendering(reset)
            if (scenario.w === 900) mouseClick(reset)
            else {
                grid.enter()
                verify(reset.activeFocus)
                keyClick(Qt.Key_Return)
            }
            compare(page.mode, 0)
            compare(search.text, "")
            compare(last().params.mode, 0)
            compare(last().params.query, "")
            respond(last(), [], false)
            verify(!reset.visible)
            verify(search.activeFocus)
        }
    }
}
