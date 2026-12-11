import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Window 2.2
import QtTest 1.2
import "../../app/gui/FogHubApi.js" as Api

Item {
    id: harness
    width: 900
    height: 630
    StackView { id: stackView; anchors.fill: parent }
    TestCase {
        id: test
        name: "CatalogDetails"
        when: windowShown
        property var originalRequest
        property var calls

        function init() {
            originalRequest = Api.request
            calls = []
            Api.request = function(kind, params, receive) {
                var call = {kind:kind, id:params.id, reply:receive, abort:function() {}}
                calls.push(call)
                return call
            }
        }
        function cleanup() {
            stackView.clear(StackView.Immediate)
            Api.request = originalRequest
        }
        function dimensions() { return [{tag:"wide", width:900}, {tag:"narrow", width:360}] }
        function open(file, args, w) {
            harness.Window.window.width = harness.width = w
            harness.Window.window.height = harness.height = 630
            var item = stackView.push(Qt.resolvedUrl("../../app/gui/" + file), args)
            verify(item)
            tryCompare(stackView, "busy", false)
            compare(calls.length, 1)
            return item
        }
        function libraryGames(first, count) {
            var games = []
            for (var i = 0; i < count; ++i) {
                var id = first + i
                games.push({id:id, name:"Test game " + id, launcher:"", image:""})
            }
            return games
        }
        function test_namesAndTags() {
            var game = Api.game({id:42, name:" ", tags:[" Solo ", {name:"Two, three"}, {}, null]}, true)
            compare(game.name, "Game #42")
            compare(game.tags, ["Solo", "Two, three"])
            compare(Api.game({id:2, name_original:" Original "}, false).name, "Original")
            compare(Api.pc({id:9, name:""}).name, "PC #9")
            compare(Api.installedGame({game_id:89, name:" "}).name, "Game #89")
            compare(Api.filterComputers([{id:88, name:""}], {})[0].name, "PC #88")
        }
        function test_gameRefresh_data() { return dimensions() }
        function test_gameRefresh(scenario) {
            var page = open("FogHubGame.qml", {gameId:8}, scenario.width)
            var game = Api.game({id:8, name:"First", tags:["One"], description:Array(650).join("Word ")}, true)
            calls[0].reply(null, game)
            var scroll = findChild(page, "gameDetailScroll")
            var title = findChild(page, "gameDetailTitle")
            var status = findChild(page, "gameRefreshError")
            verify(scroll && title && status && page.menuRefreshEnabled)
            tryCompare(title, "text", "First")
            var button = page.entryFocus
            button.forceActiveFocus(Qt.TabFocusReason)
            tryVerify(function() {return scroll.contentHeight > scroll.height})
            keyClick(Qt.Key_Down)
            tryVerify(function() {return scroll.contentY > 0})
            var y = scroll.contentY
            page.refreshFromMenu()
            verify(!page.menuRefreshEnabled)
            page.refreshFromMenu()
            compare(calls.length, 2)
            compare(calls[1].id, 8)
            calls[1].reply("network")
            verify(status.visible && page.menuRefreshEnabled && button.activeFocus)
            compare(title.text, "First")
            page.refreshFromMenu()
            var updated = Api.game({id:8, description:game.description, tags:[{name:"New"}]}, true)
            calls[2].reply(null, updated)
            tryCompare(title, "text", "Game #8")
            verify(!status.visible && button.activeFocus)
            fuzzyCompare(scroll.contentY, y, 1)
        }
        function test_libraryRefresh_data() { return dimensions() }
        function test_libraryRefresh(scenario) {
            var page = open("FogHubLibrary.qml", {pcId:93}, scenario.width)
            var host = Api.pc({id:93, name:"First"})
            var games = libraryGames(1, 50)
            calls[0].reply(null, {pc:host, games:games})
            var list = findChild(page, "libraryGameGrid")
            var search = findChild(page, "librarySearch")
            var status = findChild(page, "libraryRefreshError")
            verify(list && search && status && page.menuRefreshEnabled)
            search.forceActiveFocus()
            keyClick(Qt.Key_T)
            compare(search.text.toLowerCase(), "t")
            keyClick(Qt.Key_Down)
            tryVerify(function() {return list.activeFocus})
            list.currentIndex = 27
            list.positionViewAtIndex(26, GridView.Beginning)
            list.contentY += 7
            wait(20)
            var idAt = function(index) {return page.matches[index].id}
            var before = list.capturePosition(idAt)
            page.refreshFromMenu()
            compare(calls.length, 2)
            calls[1].reply("network")
            verify(status.visible && list.activeFocus)
            compare(page.pc.name, "First")
            compare(list.capturePosition(idAt).selectedId, before.selectedId)
            page.refreshFromMenu()
            compare(calls[2].id, 93)
            var changed = libraryGames(901, 3).concat(games)
            calls[2].reply(null, {pc:Api.pc({id:93}), games:changed})
            tryCompare(list, "count", 53)
            verify(!status.visible && list.activeFocus)
            compare(search.text.toLowerCase(), "t")
            compare(page.pc.name, "PC #93")
            var after = list.capturePosition(idAt)
            compare(after.selectedId, before.selectedId)
            compare(after.topId, before.topId)
            fuzzyCompare(after.offset, before.offset, 1)
        }
    }
}
