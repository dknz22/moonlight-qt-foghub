import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Window 2.2
import QtTest 1.2
import "../../app/gui/FogHubApi.js" as Catalog

Item {
    id: harness
    width: 900
    height: 630
    property var publicPcs: []
    property var savedPcs: []
    property bool publicFailure: false
    property var publicRequests: []
    function results(rows, query) {
        return {items: rows.filter(function(row) { return row.name.toLowerCase().indexOf(query.toLowerCase()) >= 0 }),
                regions: [{id: 4, name: "Synthetic region"}]}
    }

    QtObject {
        id: owner
        property string state: "signedIn"
        readonly property var favorites: book
    }
    QtObject {
        id: book
        property var items: []
        property var regions: []
        property int listGameId: 0
        property string listQuery: ""
        property string listState: "idle"
        property string listError: ""
        property int revision: 0
        property int calls: 0
        property bool defer: false
        signal listChanged()
        function membership(id) { return harness.savedPcs.some(function(row) { return row.id === id }) ? "yes" : "no" }
        function loadList(game, query) {
            ++calls
            listGameId = game
            listQuery = query
            listState = "loading"
            listChanged()
            if (!defer) finish()
        }
        function finish() {
            var result = harness.results(harness.savedPcs, listQuery)
            items = result.items
            regions = result.regions
            listState = "ready"
            ++revision
            listChanged()
        }
    }
    StackView {
        id: browser
        anchors.fill: parent
        Keys.onEscapePressed: pop()
    }
    Component {
        id: editor
        Item { property var account; property int pcId; property string pcName; objectName: "editorStub" }
    }
    Component {
        id: profile
        Item { property bool returnAfterSignIn; objectName: "profileStub" }
    }
    QtObject {
        id: stackView
        function push(path, options) {
            if (path.endsWith("FogHubBookmark.qml")) return browser.push(editor, options)
            if (path.endsWith("FogHubProfile.qml")) return browser.push(profile, options)
            return browser.push(Qt.resolvedUrl("../../app/gui/" + path.split("/").pop()), options || {})
        }
        function pop() { return browser.pop() }
    }
    TestCase {
        name: "FavoriteComputers"
        when: windowShown
        property var originalRequest
        function pc(id) {
            return {id: id, name: "Fog PC " + id, region: "Synthetic region", regionId: 4, gpu: "GPU",
                    cpu: "CPU", price: id, rating: 4, ping: id + 4, status: "Online", statusCode: 1}
        }
        function init() {
            owner.state = "signedIn"
            book.listState = "idle"
            book.calls = 0
            book.defer = false
            var rows = []
            for (var i = 1; i <= 45; ++i) rows.push(pc(i))
            harness.publicPcs = rows
            harness.savedPcs = rows.slice(0, 40)
            harness.publicFailure = false
            harness.publicRequests = []
            originalRequest = Catalog.request
            Catalog.request = function(kind, params, done) {
                if (kind === "pcCatalog") {
                    publicRequests.push({id: params.id, query: params.query})
                    if (publicFailure) done("network")
                    else done(null, harness.results(publicPcs, params.query))
                } else if (kind === "game") {
                    done(null, {id:params.id, name:"Selected game", genre:"Strategy", image:"", count:45})
                } else if (kind === "library") {
                    done(null, {pc: pc(params.id), games: []})
                } else fail("Unexpected catalog read " + kind)
                return {abort: function() {}}
            }
        }
        function cleanup() {
            browser.clear(StackView.Immediate)
            Catalog.request = originalRequest
        }
        function at(root, name) {
            var item = findChild(root, name)
            verify(!!item, name)
            return item
        }
        function press(item, mouse) {
            verify(item.visible && item.enabled, item.objectName || item.text)
            item.forceActiveFocus(Qt.TabFocusReason)
            if (mouse) { harness.update(); waitForRendering(harness); mouseClick(item) }
            else keyClick(Qt.Key_Return)
            tryCompare(browser, "busy", false)
        }
        function dimensions() {
            return [{tag: "wide", width: 1440, mouse: true}, {tag: "medium", width: 900, mouse: true},
                    {tag: "narrow", width: 360, mouse: false}]
        }
        function openPage(data, game) {
            harness.Window.window.width = harness.width = data.width
            harness.Window.window.height = harness.height = 630
            var page = stackView.push("FogHubComputers.qml", {account:owner, gameId:game, gameName:game ? "Selected game" : ""})
            tryCompare(browser, "busy", false)
            tryCompare(at(page,"pcsList"),"count",45)
            return page
        }
        function back() {
            keyClick(Qt.Key_Escape)
            tryCompare(browser,"busy",false)
        }
        function test_merchant_data() {
            return dimensions().concat([{tag:"small-table", width:1088, mouse:false}])
        }
        function test_merchant(data) {
            publicPcs[0].name = "10623X8"
            publicPcs[0].merchant = "Karahun"
            var page = openPage(data, data.mouse ? 0 : 95)
            var key = page.tableLayout ? "tablePcTitle" : "compactPcTitle"
            var title = at(at(page, "pcsRow1"), key)
            compare(title.text, "10623X8 · Karahun")
            var merchant = at(title, "pcMerchant")
            verify(merchant.font.pixelSize < title.nameSize && !merchant.font.bold)
            verify(!title.truncated)
            compare(at(at(page, "pcsRow2"), key).text, "Fog PC 2")
            compare(page.matchingComputers[0].name, "10623X8")
        }
        function test_featureSlots_data() { return dimensions() }
        function test_featureSlots(data) {
            publicPcs[0].resolution = "FHD|2K|4K"
            publicPcs[0].virtualDisplay = true
            publicPcs[0].microphone = true
            publicPcs[0].launcher = "Steam"
            publicPcs[0].bookingEnabled = true
            publicPcs[1].launcher = "Epic"
            publicPcs[2].microphone = true
            publicPcs[2].launcher = "Steam"
            var page = openPage(data, 95)
            var row = at(page, "pcsRow1")
            var second = at(page, "pcsRow2")
            var modes = at(row, page.tableLayout ? "pcModes" : "compactPcModes")
            compare(modes.text, "FHD|2K|4K|*")
            verify(!modes.truncated)
            verify(at(row, "pcTag0").visible && at(row, "pcTag3").visible)
            verify(!at(row, "pcTag2").visible)
            verify(at(row, "pcTag1").source.toString().endsWith("foghub_steam.svg"))
            verify(at(second, "pcTag1").source.toString().endsWith("foghub_launcher.svg"))
            var slot = at(row, "pcTag1")
            if (page.tableLayout) {
                waitForRendering(harness)
                var header = at(at(page, "pcsColumnHeaders"), "pcFeaturesHeader")
                var center = header.mapToItem(page, header.width / 2, 0).x
                var pair = at(page, "pcsRow3")
                var groups = [[at(second, "pcTag1")],
                              [at(pair, "pcTag0"), at(pair, "pcTag1")],
                              [at(row, "pcTag0"), slot, at(row, "pcTag3")]]
                groups.forEach(function(icons) {
                    var first = icons[0], last = icons[icons.length - 1]
                    var left = first.mapToItem(page, 0, 0).x
                    var right = last.mapToItem(page, last.width, 0).x
                    fuzzyCompare((left + right) / 2, center, 1)
                    compare(right - left, icons.length * first.width + (icons.length - 1) * 6)
                })
            }
            var pt = slot.mapToItem(row, slot.width / 2, slot.height / 2)
            mouseClick(row, pt.x, pt.y)
            tryCompare(browser, "depth", 2)
            tryCompare(browser, "busy", false)
            back()
            compare(browser.currentItem, page)
        }
        function test_responsiveCatalog() {
            var page = openPage({width: 1440}, 0)
            var all = at(page, "pcsAll"), search = at(page, "pcsSearch"), refresh = at(page, "pcsRefresh")
            var list = at(page, "pcsList")
            var centerY = function(item) { return item.mapToItem(page, 0, item.height / 2).y }
            tryVerify(function() { return Math.abs(centerY(all) - centerY(search)) < 1 })
            fuzzyCompare(centerY(refresh), centerY(search), 1)
            var header = at(page, "pcsColumnHeaders")
            verify(header.visible && list.width >= page.width - 128)
            var regionHeader = at(header, "pcColumn0"), row = at(list, "pcsRow1")
            var region = at(row, "pcColumn0")
            compare(region.text, "Synthetic region")
            var originX = function(item) { return item.mapToItem(page, 0, 0).x }
            tryVerify(function() { return Math.abs(originX(regionHeader) - originX(region)) < 1 })
            for (var i = 1; i < 6; ++i)
                fuzzyCompare(originX(at(header, "pcColumn" + i)), originX(at(row, "pcColumn" + i)), 1)
            var favorite = at(page, "pcsFavorites")
            favorite.forceActiveFocus(Qt.TabFocusReason)
            keyClick(Qt.Key_Tab)
            tryCompare(search, "activeFocus", true)
            keyClick(Qt.Key_Right)
            tryCompare(at(page, "pcsRegion"), "activeFocus", true)
            keyClick(Qt.Key_Right)
            tryCompare(at(page, "pcsFilters"), "activeFocus", true)
            keyClick(Qt.Key_Right)
            tryCompare(refresh, "activeFocus", true)
            keyClick(Qt.Key_Down)
            tryCompare(list, "activeFocus", true)
            keyClick(Qt.Key_Down)
            var selection = list.currentIndex
            harness.Window.window.width = harness.width = 360
            tryCompare(header, "visible", false)
            tryVerify(function() { return centerY(all) < centerY(search) })
            compare(list.currentIndex, selection)
            verify(list.activeFocus)
        }
        function test_libraryReturn_data() { return dimensions() }
        function test_libraryReturn(data) {
            var page = openPage(data, 23)
            var search = at(page, "pcsSearch"), list = at(page, "pcsList")
            press(at(page, "pcsFavorites"), data.mouse)
            search.text = "Fog"
            tryCompare(book, "listQuery", "Fog")
            page.applyFilters({regionId: 4, maxPing: null, maxPrice: null, minRating: 3, order: "price"})
            list.enter()
            list.currentIndex = 22
            list.positionViewAtIndex(21, GridView.Beginning)
            list.contentY += 6
            var before = list.capturePosition(page.idAt)
            if (data.mouse) {
                waitForRendering(harness)
                mouseClick(list.currentItem, 40, list.currentItem.height / 2)
            } else keyClick(Qt.Key_Return)
            tryCompare(browser, "depth", 2)
            tryCompare(browser, "busy", false)
            compare(browser.currentItem.pcId, before.selectedId)
            compare(browser.currentItem.gameId, 23)
            back()
            verify(list.activeFocus && page.favoritesOnly)
            compare(search.text, "Fog")
            compare(page.filters.regionId, 4)
            compare(page.filters.minRating, 3)
            compare(page.filters.order, "price")
            var after = list.capturePosition(page.idAt)
            compare(after.selectedId, before.selectedId)
            compare(after.topId, before.topId)
            fuzzyCompare(after.offset, before.offset, 1)
        }
        function test_searchFiltersGuest_data() {return dimensions()}
        function test_searchFiltersGuest(data) {
            var page = openPage(data,23)
            var search = at(page,"pcsSearch"), list = at(page,"pcsList")
            search.text = "PC 1"
            tryCompare(list,"count",11)
            page.applyFilters({regionId:4,maxPing:null,maxPrice:15,minRating:3,order:"price"})
            compare(list.count,7)
            press(at(page,"pcsFavorites"),data.mouse)
            compare(book.listGameId,23)
            compare(book.listQuery,"PC 1")
            compare(list.count,7)
            compare(at(page,"pcsRegion").text,"Synthetic region")
            verify(at(page,"pcsFilters").marked)
            search.text = "Empty"
            tryCompare(list,"count",0)
            tryCompare(book,"listQuery","Empty")
            verify(!page.failed)
            search.text = ""
            tryCompare(list,"count",15)
            owner.state = "signedOut"
            verify(!search.visible && !list.visible)
            compare(page.matchingComputers.length,0)
            var before = book.calls
            press(at(page,"pcsSignIn"),data.mouse)
            compare(browser.currentItem.returnAfterSignIn,true)
            compare(book.calls,before)
            harness.savedPcs = [pc(2)]
            owner.state = "signedIn"
            back()
            tryCompare(list,"count",1)
            compare(page.idAt(0),2)
            press(at(page,"pcsAll"),data.mouse)
            compare(search.text,"")
            compare(list.count,15)
        }
        function test_refreshAndBookmark_data() {return dimensions()}
        function test_refreshAndBookmark(data) {
            var page = openPage(data,0), list = at(page,"pcsList")
            press(at(page,"pcsFavorites"),data.mouse)
            tryCompare(list,"count",40)
            list.currentIndex = 22
            list.positionViewAtIndex(21,GridView.Beginning)
            list.forceActiveFocus()
            var selected = page.idAt(list.currentIndex)
            var anchor = list.capturePosition(page.idAt)
            keyClick(Qt.Key_Right)
            var mark = list.currentItem.bookmarkButton
            tryCompare(mark,"activeFocus",true)
            verify(mark.bookmarked)
            press(mark,data.mouse)
            compare(browser.currentItem.objectName,"editorStub")
            compare(browser.currentItem.pcId,selected)
            compare(browser.currentItem.account,owner)
            harness.savedPcs = [pc(99)].concat(harness.savedPcs)
            book.loadList(0,"")
            back()
            compare(page.idAt(list.currentIndex),selected)
            tryCompare(list.currentItem.bookmarkButton,"activeFocus",true)
            var restored = list.capturePosition(page.idAt)
            compare(restored.topId,anchor.topId)
            verify(Math.abs(restored.offset-anchor.offset) < 2)
            book.defer = true
            press(at(page,"pcsRefresh"),data.mouse)
            compare(list.count,41)
            book.listState = "error"
            book.listChanged()
            verify(page.failed)
            compare(page.idAt(list.currentIndex),selected)
            harness.savedPcs = harness.savedPcs.filter(function(row) {return row.id !== selected})
            book.defer = false
            press(at(page,"pcsRefresh"),data.mouse)
            verify(!page.failed)
            compare(list.count,40)
            verify(page.idAt(list.currentIndex) !== selected)
            compare(list.capturePosition(page.idAt).topId,anchor.topId)
            press(at(page,"pcsAll"),data.mouse)
            list.currentIndex = 22
            list.positionViewAtIndex(21,GridView.Beginning)
            var publicAnchor = list.capturePosition(page.idAt)
            harness.publicPcs = [pc(90)].concat(harness.publicPcs)
            harness.publicFailure = true
            press(at(page,"pcsRefresh"),data.mouse)
            verify(page.failed)
            compare(list.count,45)
            harness.publicFailure = false
            press(at(page,"pcsRefresh"),data.mouse)
            compare(list.count,46)
            compare(list.capturePosition(page.idAt).selectedId,publicAnchor.selectedId)
            compare(list.capturePosition(page.idAt).topId,publicAnchor.topId)
            verify(!list.currentItem.bookmarkButton.bookmarked)
        }
        function test_gameChipReturnsToOriginalDetail() {
            var game = stackView.push("FogHubGame.qml",{gameId:23,gameName:"Selected game"})
            tryCompare(browser,"busy",false)
            press(game.entryFocus,false)
            var page = browser.currentItem
            compare(page.gameId,23)
            compare(page.gameGenre,"Strategy")
            press(at(page,"pcsGameDetails"),false)
            compare(browser.depth,1)
            compare(browser.currentItem,game)
            tryCompare(game.entryFocus,"activeFocus",true)
        }
        function test_topLevelTabRestoresBookmark() {
            harness.Window.window.width = harness.width = 360
            var shell = stackView.push("FogHubTabs.qml",{currentTab:1})
            tryVerify(function() {return !!shell.currentPage})
            var page = shell.currentPage
            page.account = owner
            var list = at(page,"pcsList")
            press(at(page,"pcsFavorites"),false)
            list.currentIndex = 18
            list.positionViewAtIndex(17,GridView.Beginning)
            list.enter()
            keyClick(Qt.Key_Right)
            tryCompare(list.currentItem.bookmarkButton,"activeFocus",true)
            keyClick(Qt.Key_Return)
            tryCompare(browser,"depth",2)
            compare(browser.currentItem.pcId,19)
            back()
            tryCompare(list.currentItem.bookmarkButton,"activeFocus",true)
            keyClick(Qt.Key_Left)
            tryCompare(list.currentItem,"activeFocus",true)
            verify(!list.currentItem.bookmarkButton.activeFocus)
            var anchor = list.capturePosition(page.idAt)
            shell.currentTab = 2
            shell.currentTab = 1
            compare(shell.currentPage,page)
            compare(list.capturePosition(page.idAt).selectedId,anchor.selectedId)
            compare(list.capturePosition(page.idAt).topId,anchor.topId)
            compare(page.favoritesOnly,true)
        }
    }
}
