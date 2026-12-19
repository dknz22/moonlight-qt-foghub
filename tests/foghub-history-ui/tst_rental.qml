import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Window 2.2
import QtTest 1.2
import FogHubAccount 1.0 as Backend
import "../../app/gui/FogHubApi.js" as Catalog

Item {
    id: harness
    width: 900
    height: 630
    property var publicRate: 180
    readonly property var publicPc: ({id: 17, name: "Library PC", price: publicRate, region: "Test region",
                                     gpu: "Test GPU", status: "Online", statusCode: 1, ping: 0, rating: 4.7})
    StackView {
        id: browser
        anchors.fill: parent
        Keys.onEscapePressed: pop()
    }
    Component {
        id: appsStub
        Item {
            property int computerIndex: -1
            property bool showGames: false
            property bool fogHubRental: false
            property var rentalAccount
            property int rentalPcId
            property var rentalSessionId
            property var rentalVoice
        }
    }
    QtObject {
        id: stackView
        function push(path, options) {
            if (path === "qrc:/gui/AppView.qml") return browser.push(appsStub, options)
            return browser.push(Qt.resolvedUrl("../../app/gui/" + path.split("/").pop()), options || {})
        }
        function pop(item) { return item ? browser.pop(item) : browser.pop() }
        function get(index) { return browser.get(index) }
    }
    TestCase {
        name: "RentalTermsRoute"
        when: windowShown
        property var originalRequest
        property int publicLoads: 0
        property int unexpectedRequests: 0

        function init() {
            publicLoads = unexpectedRequests = 0
            harness.publicRate = 180
            Backend.FogHubAccount.state = "signedIn"
            Backend.FogHubAccount.balanceKopecks = 0
            originalRequest = Catalog.request
            Catalog.request = function(kind, parameters, done) {
                if (kind === "library" && parameters.id === harness.publicPc.id) {
                    publicLoads++
                    done(null, {pc: harness.publicPc, games: [{id: 23, name: "Test game", launcher: "", image: ""}]})
                } else {
                    unexpectedRequests++
                    done("unexpected request")
                }
                return {abort: function() {}}
            }
        }
        function cleanup() {
            browser.clear(StackView.Immediate)
            Catalog.request = originalRequest
            Backend.FogHubAccount.state = "signedIn"
            Backend.FogHubAccount.balanceKopecks = 0
            harness.Window.window.width = 900
            harness.Window.window.height = harness.height = 630
            compare(unexpectedRequests, 0)
        }
        function control(root, name) {
            var item = findChild(root, name)
            verify(!!item, name)
            return item
        }
        function visibleChild(item, predicate) {
            if (!item || !item.visible) return null
            if (predicate(item)) return item
            for (var i = 0; i < item.children.length; i++) {
                var match = visibleChild(item.children[i], predicate)
                if (match) return match
            }
            return null
        }
        function press(item, mouse) {
            verify(item.visible && item.enabled, item.objectName + " is available")
            item.forceActiveFocus()
            wait(0)
            if (mouse) {
                waitForItemPolished(item.parent)
                mouseClick(item)
            }
            else keyClick(Qt.Key_Return)
            tryCompare(browser, "busy", false)
        }
        function openTerms(width, gameId) {
            harness.width = width
            harness.Window.window.width = width
            var library = stackView.push("FogHubLibrary.qml", {pcId: 17, pcName: "Library PC", gameId: gameId})
            tryCompare(browser, "busy", false)
            var button = control(library, "rentalTermsButton")
            var search = visibleChild(library, function(item) { return item.placeholderText === "Find a game on this PC" })
            verify(!!search)
            search.text = "Test game"
            press(button, width === 900)
            tryCompare(browser, "depth", 2)
            var terms = browser.currentItem
            return {page: terms, library: library, opener: button, search: search, quote: control(terms, "quoteStub")}
        }
        function test_merchant_data() { return test_mic_data() }
        function test_merchant(data) {
            var route = openTerms(data.width, 23)
            var title = control(route.page, "rentalPcName")
            route.page.pc = Object.assign({}, publicPc, {merchant:"Karahun"})
            compare(title.text, "Library PC · Karahun")
            route.quote.pcInfo = {merchant:"New merchant"}
            route.quote.respond("ready", "10623X8", 3200, 16000, 300, 0)
            compare(title.text, "10623X8 · New merchant")
            verify(control(title, "pcMerchant").font.pixelSize < title.nameSize)
            compare(route.page.machineName, "10623X8")
            verify(!title.truncated)
        }
        function test_mic_data() {
            return [{tag:"wide", width:900, mouse:true}, {tag:"narrow", width:360, mouse:false}]
        }
        function test_mic(data) {
            var route = openTerms(data.width, 23)
            var controller = control(route.page, "rentalVoice")
            var toggle = control(route.page, "rentalMic")
            verify(!toggle.visible)
            route.quote.pcInfo = {microphone:true}
            route.quote.respond("ready", "Test PC", 3200, 16000, 300, 0)
            tryCompare(toggle, "visible", true)
            verify(!controller.armed)
            press(toggle, data.mouse)
            tryCompare(controller, "armed", true)
            var settings = control(route.page, "micSettings")
            press(settings, data.mouse)
            var popup = control(route.page, "micDialog")
            tryCompare(popup, "opened", true)
            press(control(popup.contentItem, "micTest"), data.mouse)
            verify(controller.testing)
            press(control(popup.contentItem, "micDenoise"), data.mouse)
            verify(controller.options.denoise)
            press(control(popup.contentItem, "micPtt"), data.mouse)
            verify(controller.options.ptt)
            var shortcut = control(popup.contentItem, "micKey_talk")
            compare(shortcut.currentIndex, 7)
            shortcut.forceActiveFocus(Qt.TabFocusReason)
            shortcut.activated(5)
            compare(controller.options.talk, 6)
            tryCompare(shortcut, "activeFocus", true)
            compare(shortcut.currentIndex, 5)
            if (data.mouse) press(control(popup.contentItem, "micDone"), true)
            else keyClick(Qt.Key_Escape)
            tryCompare(popup, "visible", false)
            tryCompare(settings, "activeFocus", true)
            verify(!controller.testing)
            verify(controller.armed)
            route.quote.setActive(42)
            verify(controller.armed)
            route.quote.setActive(43)
            verify(!controller.armed)
        }
        function back() {
            keyClick(Qt.Key_Escape)
            tryCompare(browser, "busy", false)
        }
        function test_returnFromTopUp_data() {
            return [{tag: "wide-with-game", width: 900, gameId: 23},
                    {tag: "narrow-without-game", width: 360, gameId: 0}]
        }
        function test_returnFromTopUp(data) {
            var route = openTerms(data.width, data.gameId)
            var quote = route.quote
            tryVerify(function() {return quote.loads > 0})
            compare(quote.requestedPc, 17)
            compare(quote.requestedGame, data.gameId)
            quote.respond("ready", "Quoted PC", 27000, 100, 0, 0)
            compare(control(route.page, "rentalPcName").text, "Quoted PC")
            compare(control(route.page, "rentalRate").text, "270 ₽/h")
            compare(control(route.page, "rentalTime").text, "0 min")
            verify(!!visibleChild(route.page, function(item) {
                return item.text === "Your balance covers less than one hour at this rate."
            }))
            var count = quote.loads
            press(control(route.page, "rentalTopUp"), data.width === 360)
            tryCompare(browser, "depth", 3)
            var topUp = browser.currentItem
            tryVerify(function() {return topUp.wallet && topUp.wallet.plansCalls > 0})
            var wallet = topUp.wallet
            press(control(topUp, "topUpPlan73"), false)
            compare(wallet.createCalls, 0, "viewing amounts must not create an invoice")
            back()
            compare(browser.currentItem, route.page)
            tryVerify(function() {return quote.loads > count})
            compare(quote.requestedPc, 17)
            compare(quote.requestedGame, data.gameId)
            quote.respond("ready", "Repriced PC", 12000, 7000, 35, 3)
            tryCompare(control(route.page, "rentalTopUp"), "activeFocus", true)
            compare(control(route.page, "rentalPcName").text, "Repriced PC")
            compare(control(route.page, "rentalRate").text, "120 ₽/h")
            compare(control(route.page, "rentalBalance").text, "70 ₽")
            compare(control(route.page, "rentalTime").text, "35 min")
            verify(!!visibleChild(route.page, function(item) {return item.text === "Online · Test region"}))
            press(control(route.page, "rentalHardwareToggle"), false)
            tryVerify(function() {
                return !!visibleChild(route.page, function(item) {return item.text === "Graphics card · Test GPU"})
            })
            back()
            compare(browser.currentItem, route.library)
            tryVerify(function() {return route.opener.activeFocus})
            compare(route.search.text, "Test game")
            compare(publicLoads, 1)
        }
        function test_features_data() { return test_returnFromTopUp_data() }
        function test_features(data) {
            var route = openTerms(data.width, 23)
            var page = route.page
            route.quote.pcInfo = {resolution:"FHD|2K|4K", virtualDisplay:true, microphone:true,
                                  bookingEnabled:true, freeInstall:false, cpu:"i9-14900KF", ram:32}
            route.quote.gameInfo = {id:23, name:"Test game", launcher:"Steam"}
            route.quote.respond("ready", "2c2X22", 3200, 16000, 300, 45)
            var display = control(page, "rentalFeature_screen")
            tryCompare(display, "text", "FHD | 2K | 4K | *")
            compare(control(page, "rentalFeature_mic").text, "Supported")
            compare(control(page, "rentalFeature_install").text, "Not allowed")
            compare(control(page, "rentalFeature_calendar").text, "Available")
            compare(control(page, "rentalGame").text, "Test game · Steam")
            var toggle = control(page, "rentalHardwareToggle")
            var start = control(page, "rentalStart")
            tryCompare(start, "activeFocus", true)
            keyClick(Qt.Key_Up)
            tryCompare(control(page, "micSettings"), "activeFocus", true)
            keyClick(Qt.Key_Up)
            tryCompare(control(page, "rentalMic"), "activeFocus", true)
            keyClick(Qt.Key_Up)
            tryCompare(control(page, "rentalEarnBonus"), "activeFocus", true)
            keyClick(Qt.Key_Up)
            keyClick(Qt.Key_Up)
            tryCompare(toggle, "activeFocus", true)
            verify(toggle.Accessible.checkable)
            compare(toggle.Accessible.checked, false)
            keyClick(Qt.Key_Return)
            tryCompare(toggle.Accessible, "checked", true)
            tryVerify(function() {
                return !!visibleChild(page, function(item) { return item.text === "Memory · 32 GB" })
            })
            keyClick(Qt.Key_Escape)
            tryCompare(browser, "busy", false)
            compare(browser.currentItem, route.library)
        }
        function test_signInAndResume() {
            Backend.FogHubAccount.state = "signedOut"
            var route = openTerms(360, 23)
            var quote = route.quote
            var signIn = control(route.page, "rentalSignIn")
            press(signIn, false)
            tryCompare(browser, "depth", 3)
            compare(browser.currentItem.account, Backend.FogHubAccount)
            compare(browser.currentItem.returnAfterSignIn, true)
            compare(quote.loads, 0)
            Backend.FogHubAccount.state = "signedIn"
            tryCompare(browser, "depth", 2)
            tryCompare(browser, "busy", false)
            compare(browser.currentItem, route.page)
            tryVerify(function() {return quote.loads > 0})
            compare(quote.requestedPc, 17)
            compare(quote.requestedGame, 23)
            quote.respond("ready", "After sign-in", 18000, 6000, 20, 0)
            compare(control(route.page, "rentalPcName").text, "After sign-in")
        }
        function test_freeAndEmptyBalance() {
            var route = openTerms(360, 0)
            var quote = route.quote
            tryVerify(function() {return quote.loads > 0})
            quote.respond("ready", "Free PC", 0, 0, -1, 0)
            compare(control(route.page, "rentalRate").text, "Free")
            compare(control(route.page, "rentalTime").text, "No balance needed")
            var before = quote.loads
            press(control(route.page, "rentalRefresh"), true)
            tryVerify(function() {return quote.loads > before})
            quote.respond("ready", "Free PC", 18000, 0, 0, 0)
            var time = control(route.page, "rentalTime")
            verify(time.visible)
            verify(time.text.indexOf("0") >= 0)
        }
        function test_unavailableQuote_data() {
            return [{tag: "forbidden", state: "forbidden", price: 180, rate: "180 ₽/h"},
                    {tag: "busy-without-quote", state: "busy", price: 180, rate: "180 ₽/h"},
                    {tag: "unconfirmed-free", state: "forbidden", price: 0, rate: "Free"},
                    {tag: "missing-public-rate", state: "forbidden", price: null, rate: "Unavailable"}]
        }
        function test_unavailableQuote(data) {
            harness.publicRate = data.price
            var route = openTerms(900, 23)
            var quote = route.quote
            tryVerify(function() {return quote.loads > 0})
            quote.respond(data.state, "", -1, 0, -1, -1)
            var rate = control(route.page, "rentalRate")
            tryVerify(function() {return rate.visible && rate.text === data.rate})
            compare(control(route.page, "rentalPcName").text, "Library PC")
            var time = control(route.page, "rentalTime")
            if (data.price > 0) {
                Backend.FogHubAccount.balanceKopecks = 7500
                tryCompare(time, "text", "25 min")
                verify(!!visibleChild(route.page, function(item) {
                    return item.text === "The estimate uses the catalog rate and your last known profile balance."
                }))
            } else {
                verify(!time.visible)
            }
            verify(control(route.page, "rentalRefresh").visible)
        }
        function test_busyWithConfirmedQuote() {
            var route = openTerms(360, 23)
            tryVerify(function() {return route.quote.loads > 0})
            route.quote.respond("busy", "Busy PC", 24000, 10000, 25, 4)
            compare(control(route.page, "rentalPcName").text, "Busy PC")
            compare(control(route.page, "rentalRate").text, "240 ₽/h")
            compare(control(route.page, "rentalTime").text, "25 min")
        }
        function test_startConfirmation_data() {
            return [{tag: "wide-mouse", width: 900, mouse: true}, {tag: "narrow-keyboard", width: 360, mouse: false}]
        }
        function test_repeatOffer_data() { return test_startConfirmation_data() }
        function test_repeatOffer(data) {
            var route = openTerms(data.width, 0)
            var quote = route.quote
            var page = route.page
            var pairing = control(page, "pairingStub")
            quote.respond("ready", "Current workstation", 20000, 20000, 60, 15)
            pairing.savedHost = true
            press(control(page, "rentalRefresh"), false)
            verify(quote.hint)
            quote.resume = true
            quote.requiresPin = false
            quote.gameInfo = {id: 61, name: "Current game", launcher: "Test launcher"}
            quote.pcInfo = {hardwareRating: 0, rating: 4.9}
            quote.respond("ready", "Current workstation", 20000, 20000, 60, 15)
            var game = control(page, "rentalGame")
            var metrics = control(page, "rentalMetrics")
            compare(game.text, "Current game · Test launcher")
            var ratingText = Number(4.9).toLocaleString(Qt.locale(), 'f', 1)
            var hardwareText = Number(0).toLocaleString(Qt.locale(), 'f', 1)
            compare(metrics.text, "Ping 0 ms · Rating " + ratingText + "/5 · Hardware " + hardwareText + "/5")
            var start = control(page, "rentalStart")
            tryCompare(start, "activeFocus", true)
            keyClick(Qt.Key_Up)
            var earn = control(page, "rentalEarnBonus")
            tryCompare(earn, "activeFocus", true)
            verify(earn.marked)
            keyClick(Qt.Key_Left)
            var spend = control(page, "rentalSpendBonus")
            tryCompare(spend, "activeFocus", true)
            keyClick(Qt.Key_Return)
            verify(quote.useBonus)
            verify(spend.marked && !earn.marked)
            press(control(page, "rentalTopUp"), false)
            back()
            verify(quote.hint)
            quote.respond("ready", "Current workstation", 25000, 20000, 48, 12)
            tryVerify(function() {return control(page, "rentalStartStatus").text.indexOf("hourly rate has changed") >= 0})
            verify(spend.marked)
            press(start, false)
            var dialog = control(page, "rentalConfirmation")
            var cancel = control(dialog.contentItem, "rentalCancel")
            tryCompare(cancel, "activeFocus", true)
            compare(control(dialog.contentItem, "rentalConfirmGame").text, game.text)
            compare(control(dialog.contentItem, "rentalConfirmMetrics").text, metrics.text)
            compare(control(dialog.contentItem, "rentalConfirmBilling").text, "Use bonus minutes · 12 min available")
            quote.gameInfo = {id: 61, name: "Renamed game", launcher: "Another launcher"}
            tryCompare(dialog, "visible", false)
            compare(quote.confirmations, 0)
            press(earn, false)
            press(start, false)
            tryCompare(dialog, "visible", true)
            compare(control(dialog.contentItem, "rentalConfirmBilling").text, "Earn minutes · Keep your 12 bonus min")
            press(control(dialog.contentItem, "rentalConfirm"), false)
            verify(pairing.approvedRepeat && !pairing.approvedBonus)
            compare(quote.confirmations, 1)
            verify(!control(page, "rentalContinue").visible)
        }

        function test_removedPairRequiresRefresh() {
            var route = openTerms(360, 23)
            var pairing = control(route.page, "pairingStub")
            pairing.savedHost = true
            route.page.refreshTerms()
            route.quote.resume = true
            route.quote.requiresPin = false
            route.quote.respond("ready", "Test PC", 15000, 30000, 120, 5)
            var start = control(route.page, "rentalStart")
            press(start, false)
            var dialog = control(route.page, "rentalConfirmation")
            tryCompare(dialog, "visible", true)
            pairing.savedHost = false
            press(control(dialog.contentItem, "rentalConfirm"), false)
            verify(!start.visible)
            compare(route.quote.confirmations, 0)
            tryCompare(control(route.page, "rentalRefresh"), "activeFocus", true)
            verify(control(route.page, "rentalStartStatus").text.indexOf("saved pairing has changed") >= 0)
        }
        function test_startConfirmation(data) {
            harness.Window.window.height = harness.height = data.width === 360 ? 440 : 572
            var route = openTerms(data.width, 23)
            var quote = route.quote
            quote.respond("ready", "Test workstation", 9000, 18000, 120, 0)
            var start = control(route.page, "rentalStart")
            var dialog = control(route.page, "rentalConfirmation")
            var cancel = control(dialog.contentItem, "rentalCancel")
            var confirm = control(dialog.contentItem, "rentalConfirm")
            verify(!findChild(dialog.contentItem, "rentalPin"))
            verify(!findChild(dialog.contentItem, "rentalOpenMoonlight"))
            var pairing = control(route.page, "pairingStub")
            if (data.mouse) verify(waitForRendering(start), "the newly revealed start action has reached the window")
            press(start, data.mouse)
            tryCompare(dialog, "visible", true)
            tryCompare(cancel, "activeFocus", true)
            compare(quote.confirmations, 0)
            compare(control(dialog.contentItem, "rentalConfirmPc").text, "Test workstation")
            compare(control(dialog.contentItem, "rentalConfirmRate").text, "90 ₽/h")
            verify(!control(dialog.contentItem, "rentalInsecureNotice").visible)
            verify(dialog.width < harness.width && dialog.height < harness.height)
            var rate = control(dialog.contentItem, "rentalConfirmRate")
            var bottom = rate.mapToItem(harness, 0, rate.height).y
            verify(bottom > 0 && bottom < cancel.mapToItem(harness, 0, 0).y, "rate is visible above the actions")
            keyClick(Qt.Key_Return)
            tryCompare(dialog, "visible", false)
            tryCompare(start, "activeFocus", true)
            compare(quote.confirmations, 0)
            compare(pairing.requests, 0)

            press(start, data.mouse)
            tryCompare(cancel, "activeFocus", true)
            keyClick(Qt.Key_Escape)
            tryCompare(dialog, "visible", false)
            compare(browser.currentItem, route.page)
            compare(quote.confirmations, 0)

            press(start, data.mouse)
            tryCompare(cancel, "activeFocus", true)
            quote.respond("ready", "Repriced PC", 12000, 18000, 90, 0)
            tryCompare(dialog, "visible", false)
            compare(quote.confirmations, 0, "a changed offer dismisses pending consent")
            press(start, data.mouse)
            tryCompare(cancel, "activeFocus", true)
            quote.insecure = true
            tryCompare(dialog, "visible", false)
            compare(quote.confirmations, 0, "changing insecure mode requires fresh consent")
            press(start, data.mouse)
            tryCompare(cancel, "activeFocus", true)
            verify(control(dialog.contentItem, "rentalInsecureNotice").visible)
            compare(control(dialog.contentItem, "rentalConfirmRate").text, "120 ₽/h")
            verify(confirm.enabled)
            keyClick(Qt.Key_Right)
            tryCompare(confirm, "activeFocus", true)
            if (data.mouse) mouseDoubleClickSequence(confirm)
            else {
                keyClick(Qt.Key_Return)
                keyClick(Qt.Key_Return)
            }
            tryCompare(pairing, "requests", 1)
            tryCompare(dialog, "visible", false)
            verify(!start.visible || !start.enabled)
            compare(quote.confirmations, 0)
            pairing.finishPairing()
            pairing.finishPairing()
            compare(quote.confirmations, 1, "a single consent starts once after automatic pairing")

            quote.startState = "pairing"
            verify(control(route.page, "rentalStartStatus").text.length > 0)
            quote.startState = "starting"
            verify(control(route.page, "rentalStartStatus").text.length > 0)
            quote.respond("ready", "Repriced PC", 14500, 18000, 74, 0)
            quote.startState = "changed"
            compare(quote.confirmations, 1)
            waitForItemPolished(start.parent)
            press(start, data.mouse)
            tryCompare(dialog, "visible", true)
            tryCompare(cancel, "activeFocus", true)
            compare(control(dialog.contentItem, "rentalConfirmRate").text, "145 ₽/h")
            press(confirm, data.mouse)
            compare(pairing.requests, 2)
            pairing.finishPairing()
            compare(quote.confirmations, 2)
            quote.sessionId = 875
            quote.startState = "active"
            tryVerify(function() {return control(route.page, "rentalSession").text.indexOf("875") >= 0})
            verify(!start.visible || !start.enabled)
        }
        function test_cancelAutomaticPairing_data() {
            return [{tag: "changed-price", change: "price"}, {tag: "active-discovered", change: "active"},
                    {tag: "another-page", change: "covered"},
                    {tag: "signed-out", change: "account"}]
        }
        function test_cancelAutomaticPairing(data) {
            var route = openTerms(360, 23)
            var quote = route.quote
            quote.respond("ready", "Test PC", 9000, 18000, 120, 0)
            var pairing = control(route.page, "pairingStub")
            press(control(route.page, "rentalStart"), false)
            var dialog = control(route.page, "rentalConfirmation")
            press(control(dialog.contentItem, "rentalConfirm"), false)
            compare(pairing.requests, 1)
            if (data.change === "price") quote.respond("ready", "Test PC", 9500, 18000, 113, 0)
            else if (data.change === "active") {
                quote.activeAccessState = "checking"
                quote.sessionId = 875
                quote.startState = "active"
            }
            else if (data.change === "account") Backend.FogHubAccount.state = "signedOut"
            else browser.push(appsStub)
            tryCompare(pairing, "state", "idle")
            pairing.finishPairing()
            compare(quote.confirmations, 0)
            if (data.change === "active") compare(quote.activeAccessState, "checking", "active access is independent of new-rental consent")
        }
        function test_openAfterNewRental_data() {
            return [{tag:"first-pair", repeat:false}, {tag:"saved-pair", repeat:true}]
        }
        function test_connectAgainRequestsSeparateQuote() {
            var route = openTerms(360, 23)
            var quote = route.quote
            var pairing = control(route.page, "pairingStub")
            pairing.savedHost = true
            route.page.refreshTerms()
            quote.resume = true
            quote.requiresPin = false
            quote.respond("ready", "Test PC", 3000, 10000, 200, 0)
            press(control(route.page, "rentalConnectAgain"), false)
            compare(quote.hint, false)
            compare(pairing.requests, 0)
            quote.resume = false
            quote.requiresPin = true
            quote.respond("ready", "Test PC", 3000, 10000, 200, 0)
            quote.changed()
            var dialog = control(route.page, "rentalConfirmation")
            tryCompare(dialog, "visible", true)
            press(control(dialog.contentItem, "rentalConfirm"), false)
            compare(pairing.requests, 1)
            compare(pairing.approvedRepeat, false)
        }
        function test_continueAfterClosedSession_data() {
            return [{tag:"requires-pin", initial:"ready", allowed:false},
                    {tag:"temporarily-unavailable", initial:"missing", allowed:false},
                    {tag:"allows-resume", initial:"ready", allowed:true}]
        }
        function test_continueAfterClosedSession(data) {
            var route = openTerms(360, 23)
            route.page.previousSessionId = 42
            var quote = route.quote
            var pairing = control(route.page, "pairingStub")
            pairing.savedHost = true
            route.page.refreshTerms()
            var button = control(route.page, "rentalStart")
            compare(quote.hint, true)
            verify(!button.visible)
            quote.resume = data.allowed
            quote.requiresPin = !data.allowed
            quote.respond(data.initial, "Test PC", 3200, 10000, 185, 0)
            compare(button.visible, data.initial === "ready")
            compare(control(route.page, "rentalConnectAgain").visible, data.allowed)
            if (button.visible) {
                compare(button.text, data.allowed ? "Continue" : "Connect again")
                press(button, false)
                var dialog = control(route.page, "rentalConfirmation")
                tryCompare(dialog, "visible", true)
                compare(dialog.offer.resume, data.allowed)
            }
            compare(pairing.requests, 0)
            compare(quote.confirmations, 0)
        }
        function test_openAfterNewRental(data) {
            var route = openTerms(360, 23)
            var quote = route.quote
            var pairing = control(route.page, "pairingStub")
            pairing.savedHost = data.repeat
            route.page.refreshTerms()
            quote.resume = data.repeat
            quote.requiresPin = !data.repeat
            quote.respond("ready", "Test PC", 3000, 10000, 200, 0)
            compare(control(route.page, "rentalConnectAgain").visible, data.repeat)
            press(control(route.page, "rentalStart"), false)
            var dialog = control(route.page, "rentalConfirmation")
            press(control(dialog.contentItem, "rentalConfirm"), false)
            if (!data.repeat) pairing.finishPairing()
            quote.startedHere = true
            quote.setActive(875)
            if (!data.repeat) {
                compare(quote.accessRequests, 0)
                pairing.savedHost = true
                pairing.state = "paired"
            }
            tryCompare(quote, "accessRequests", 1)
            quote.finishActiveAccess()
            compare(pairing.openCalls, 1)
            pairing.hostReady(2, "Ready PC")
            tryCompare(browser, "depth", 3)
            compare(browser.currentItem.computerIndex, 2)
            compare(quote.confirmations, 1)
        }
        function test_continueRental_data() { return test_startConfirmation_data() }
        function test_continueRental(data) {
            var route = openTerms(data.width, 23)
            var quote = route.quote
            var pairing = control(route.page, "pairingStub")
            quote.setActive(875)
            var resume = control(route.page, "rentalContinue")
            verify(!control(route.page, "rentalStart").visible)
            verify(!resume.visible)
            tryVerify(function() {
                var text = control(route.page, "rentalStartStatus").text
                return text.indexOf("no saved Moonlight pairing") >= 0
            })
            compare(control(route.page, "rentalSession").text, "Active rental · Session #875")
            verify(!control(route.page, "rentalRate").visible)
            pairing.savedHost = true
            tryCompare(resume, "visible", true)
            tryCompare(resume, "activeFocus", true)
            quote.activeAccessReady()
            pairing.hostReady(2, "Unrequested PC")
            compare(pairing.openCalls, 0)
            compare(browser.currentItem, route.page)
            if (data.mouse) {
                resume.update()
                verify(waitForRendering(resume), "the newly revealed action is laid out and rendered before the click")
            }
            press(resume, data.mouse)
            compare(quote.accessRequests, 1)
            compare(pairing.openCalls, 0)
            verify(!resume.enabled)
            quote.finishActiveAccess()
            quote.activeAccessReady()
            compare(pairing.openCalls, 1)
            pairing.hostReady(7, "Verified PC")
            pairing.hostReady(4, "Late duplicate")
            tryCompare(browser, "depth", 3)
            compare(browser.currentItem.computerIndex, 7)
            compare(browser.currentItem.objectName, "Verified PC")
            compare(browser.currentItem.showGames, true)
            compare(browser.currentItem.fogHubRental, true)
            compare(browser.currentItem.rentalAccount, route.page.account)
            compare(browser.currentItem.rentalPcId, route.page.pcId)
            compare(browser.currentItem.rentalSessionId, 875)
            compare(quote.confirmations, 0)
            compare(pairing.requests, 0, "continuing never creates a new pairing or rental")
            back()
            compare(browser.currentItem, route.page)
            tryVerify(function() {return quote.loads >= 2})
            quote.setActive(875)
            tryCompare(resume, "activeFocus", true)
        }
        function test_homeRepeat_data() {
            return [{tag:"resume", action:"continue", supportsResume:true, review:true},
                    {tag:"fresh", action:"fresh", supportsResume:false, review:true},
                    {tag:"resume-no-longer-available", action:"continue", supportsResume:false, review:false}]
        }
        function test_homeRepeat(data) {
            var page = stackView.push("FogHubRentalTerms.qml", {pcId:17, pcName:"Saved PC",
                                      account:Backend.FogHubAccount, homeAction:data.action})
            var quote = control(page, "quoteStub")
            var pairing = control(page, "pairingStub")
            pairing.savedHost = true
            page.needsLoad = true
            page.loadIfNeeded()
            tryVerify(function() {return quote.loads > 0 && page.current})
            compare(quote.hint, data.action === "continue")
            quote.resume = data.supportsResume
            quote.requiresPin = !data.supportsResume
            quote.pcInfo = {microphone: true}
            quote.respond("ready", "Saved PC", 8000, 3400, 25, 0)
            tryCompare(page, "homeAction", "")
            var dialog = control(page, "rentalConfirmation")
            compare(dialog.visible, data.review)
            if (data.review) {
                compare(dialog.offer.resume, data.supportsResume)
                var microphone = control(dialog.contentItem, "confirmMicrophone")
                tryCompare(microphone, "visible", true)
                verify(!microphone.checked)
                press(microphone, data.supportsResume)
                tryCompare(control(page, "rentalVoice"), "armed", true)
                keyClick(Qt.Key_Down)
                tryCompare(control(dialog.contentItem, "rentalCancel"), "activeFocus", true)
            }
            compare(quote.confirmations, 0)
            compare(pairing.requests, 0)
        }
        function test_homeActiveReturn() {
            var page = stackView.push("FogHubRentalTerms.qml", {pcId:17, expectedSessionId:875, homeAction:"return",
                                      account:Backend.FogHubAccount})
            var quote = control(page, "quoteStub")
            tryCompare(quote, "requestedSessionId", 875)
            var pairing = control(page, "pairingStub")
            pairing.savedHost = true
            quote.setActive(875)
            tryCompare(quote, "accessRequests", 1)
            quote.finishActiveAccess()
            compare(pairing.openCalls, 1)
            compare(quote.confirmations, 0)
        }
        function test_resumeFromHistory() {
            var route = stackView.push("FogHubRentalTerms.qml", {pcId: 17, expectedSessionId: 875,
                                       pcName: "History PC", account: Backend.FogHubAccount})
            tryCompare(browser, "busy", false)
            var quote = control(route, "quoteStub")
            tryCompare(quote, "requestedSessionId", 875)
            compare(quote.requestedPc, 17)
            quote.respond("ready", "Test PC", 9000, 18000, 120, 0)
            verify(!control(route, "rentalStart").visible, "history never offers a new rental")
            var pairing = control(route, "pairingStub")
            pairing.savedHost = true
            quote.setActive(876)
            verify(!control(route, "rentalContinue").visible)
            quote.setActive(875)
            var resume = control(route, "rentalContinue")
            tryCompare(resume, "visible", true)
            press(resume, false)
            quote.setActive(876)
            quote.finishActiveAccess()
            pairing.hostReady(3, "Changed session")
            compare(pairing.openCalls, 0)
            compare(browser.currentItem, route)
            compare(quote.confirmations, 0)
        }
        function test_abandonedContinuation_data() {
            return [{tag: "no-longer-paired", change: "pair"}, {tag: "signed-out", change: "account"},
                    {tag: "covered-before-access", change: "remote"}, {tag: "covered-before-host", change: "host"}]
        }
        function test_abandonedContinuation(data) {
            var route = openTerms(360, 23)
            var quote = route.quote
            var pairing = control(route.page, "pairingStub")
            pairing.savedHost = true
            quote.setActive(875)
            var resume = control(route.page, "rentalContinue")
            tryCompare(resume, "visible", true)
            press(resume, false)
            compare(quote.accessRequests, 1)
            if (data.change === "host") {
                quote.finishActiveAccess()
                compare(pairing.openCalls, 1)
            }
            if (data.change === "pair") pairing.savedHost = false
            else if (data.change === "account") Backend.FogHubAccount.state = "signedOut"
            else browser.push(appsStub)
            tryCompare(browser, "busy", false)
            var originalPage = browser.currentItem
            if (data.change !== "host") quote.finishActiveAccess()
            pairing.hostReady(3, "Stale access")
            compare(browser.currentItem, originalPage)
            compare(pairing.openCalls, data.change === "host" ? 1 : 0)
            compare(pairing.requests, 0)
            compare(quote.confirmations, 0)
        }
        function test_unresolvedStart() {
            var route = openTerms(360, 23)
            var quote = route.quote
            quote.respond("ready", "Test workstation", 10000, 10000, 60, 0)
            quote.startState = "uncertain"
            var start = control(route.page, "rentalStart")
            verify(!start.visible || !start.enabled)
            press(control(route.page, "rentalCheckStatus"), false)
            compare(quote.statusChecks, 1)
            compare(quote.confirmations, 0)
            quote.startError = "network"
            quote.startState = "error"
            verify(control(route.page, "rentalStartStatus").text.length > 0)
            compare(quote.confirmations, 0)
        }
        function test_endRental_data() {
            return [{tag: "wide-mouse-paired", width: 900, paired: true},
                    {tag: "narrow-keyboard-unpaired", width: 360, paired: false}]
        }
        function test_endRental(data) {
            harness.Window.window.height = harness.height = data.width === 360 ? 440 : 572
            var route = openTerms(data.width, 23)
            var page = route.page, quote = route.quote
            var closer = control(page, "endStub"), pairing = control(page, "pairingStub")
            var end = control(page, "rentalEnd"), dialog = control(page, "rentalEndConfirmation")
            var cancel = control(dialog.contentItem, "rentalEndCancel"), accept = control(dialog.contentItem, "rentalEndConfirm")
            verify(!end.visible)
            pairing.savedHost = data.paired
            quote.pcName = "Test workstation"
            quote.setActive(875)
            tryCompare(end, "visible", true)
            tryCompare(closer, "sessionId", 875)
            compare(closer.pcId, 17)
            compare(closer.confirmations, 0)
            press(end, data.paired)
            tryCompare(cancel, "activeFocus", true)
            compare(control(dialog.contentItem, "rentalEndPc").text, "Test workstation")
            compare(control(dialog.contentItem, "rentalEndSession").text, "Session #875")
            verify(dialog.width < harness.width && dialog.height < harness.height)
            keyClick(Qt.Key_Return)
            tryCompare(dialog, "visible", false)
            tryCompare(end, "activeFocus", true)
            compare(closer.confirmations, 0)
            press(end, data.paired)
            tryCompare(cancel, "activeFocus", true)
            keyClick(Qt.Key_Escape)
            tryCompare(dialog, "visible", false)
            compare(browser.currentItem, page)
            compare(closer.confirmations, 0)
            press(end, data.paired)
            tryCompare(cancel, "activeFocus", true)
            keyClick(Qt.Key_Right)
            tryCompare(accept, "activeFocus", true)
            if (data.paired) mouseDoubleClickSequence(accept)
            else { keyClick(Qt.Key_Return); keyClick(Qt.Key_Return) }
            tryCompare(closer, "confirmations", 1)
            compare(closer.state, "checking")
            verify(!end.enabled)
            closer.finishPreflight()
            compare(closer.posts, 1)
            verify(control(page, "rentalEndStatus").text.indexOf("875") >= 0)
            var before = quote.loads
            closer.finishClosed()
            tryCompare(quote, "loads", before + 1)
            compare(quote.requestedPc, 17)
            compare(quote.requestedGame, 23)
            quote.startState = "idle"
            quote.respond("ready", "Test workstation", 9000, 9000, 60, 0)
            tryCompare(control(page, "rentalEndStatus"), "text", "Session #875 has ended.")
            verify(!end.visible && !control(page, "rentalContinue").visible)
            tryCompare(control(page, "rentalTopUp"), "activeFocus", true)
            verify(!control(page, "rentalConfirmation").visible)
            compare(quote.confirmations, 0)
            compare(pairing.requests, 0)
            compare(closer.posts, 1)
        }
        function test_endUncertain() {
            var route = openTerms(360, 23)
            var page = route.page, closer = control(page, "endStub")
            route.quote.setActive(875)
            var end = control(page, "rentalEnd"), dialog = control(page, "rentalEndConfirmation")
            press(end, false)
            press(control(dialog.contentItem, "rentalEndConfirm"), false)
            closer.finishPreflight()
            closer.state = "uncertain"
            var check = control(page, "rentalCheckStatus")
            tryCompare(check, "activeFocus", true)
            verify(!end.visible)
            press(check, false)
            compare(closer.statusChecks, 1)
            compare(closer.posts, 1)
            closer.error = "active"
            closer.state = "ready"
            tryCompare(control(page, "rentalEndStatus"), "text", "Session #875 is still active.")
            verify(!dialog.visible)
            press(end, false)
            tryCompare(control(dialog.contentItem, "rentalEndCancel"), "activeFocus", true)
            compare(closer.posts, 1)
            keyClick(Qt.Key_Escape)
            tryCompare(dialog, "visible", false)
            closer.prepare(875, 17)
            route.quote.activeAccessState = "checking"
            closer.error = "forbidden"
            closer.state = "error"
            tryCompare(control(page, "rentalEndStatus"), "text", "FogHub declined the request to end this rental.")
            verify(!end.visible, "an error requires refreshing before another end attempt")
            var refresh = control(page, "rentalRefresh")
            tryCompare(refresh, "activeFocus", true)
            var before = route.quote.loads
            press(refresh, false)
            tryCompare(route.quote, "loads", before + 1)
            route.quote.setActive(875)
            verify(end.visible)
            compare(closer.posts, 1)
        }
        function test_endTargetChanges_data() {
            return [{tag: "changed-in-dialog", change: "review"}, {tag: "changed-during-check", change: "check"},
                    {tag: "page-covered", change: "covered"}, {tag: "signed-out", change: "account"}]
        }
        function test_endTargetChanges(data) {
            var route = openTerms(360, 23), quote = route.quote
            quote.setActive(875)
            var closer = control(route.page, "endStub"), dialog = control(route.page, "rentalEndConfirmation")
            press(control(route.page, "rentalEnd"), false)
            tryCompare(dialog, "visible", true)
            if (data.change !== "review") press(control(dialog.contentItem, "rentalEndConfirm"), false)
            if (data.change === "review" || data.change === "check") quote.setActive(876)
            else if (data.change === "account") Backend.FogHubAccount.state = "signedOut"
            else browser.push(appsStub)
            tryCompare(dialog, "visible", false)
            closer.finishPreflight()
            compare(closer.posts, 0)
            if (data.change === "review") compare(closer.confirmations, 0)
        }
        function test_endReviewFromHistory_data() {
            return [{tag: "cancel", submit: false}, {tag: "success", submit: true}]
        }
        function test_endReviewFromHistory(data) {
            var detail = browser.push(appsStub)
            var page = stackView.push("FogHubRentalTerms.qml", {pcId: 17, expectedSessionId: 875, reviewEndOnLoad: true,
                                      pcName: "History PC", account: Backend.FogHubAccount})
            tryCompare(browser, "busy", false)
            var quote = control(page, "quoteStub"), closer = control(page, "endStub")
            var dialog = control(page, "rentalEndConfirmation")
            tryCompare(quote, "requestedSessionId", 875)
            quote.setActive(876)
            verify(!dialog.visible)
            quote.setActive(875)
            tryCompare(control(dialog.contentItem, "rentalEndCancel"), "activeFocus", true)
            compare(control(dialog.contentItem, "rentalEndPc").text, "History PC")
            compare(closer.confirmations, 0)
            if (data.submit) {
                press(control(dialog.contentItem, "rentalEndConfirm"), false)
                closer.finishPreflight()
                compare(closer.posts, 1)
                closer.finishClosed()
            } else {
                compare(closer.posts, 0)
                keyClick(Qt.Key_Return)
            }
            tryCompare(browser, "depth", 1)
            tryCompare(browser, "busy", false)
            compare(browser.currentItem, detail)
        }
        function test_endedHistorySession() {
            var page = stackView.push("FogHubRentalTerms.qml", {pcId: 17, expectedSessionId: 875, reviewEndOnLoad: true,
                                      pcName: "History PC", account: Backend.FogHubAccount})
            tryCompare(browser, "busy", false)
            var quote = control(page, "quoteStub")
            quote.startError = "closed"
            quote.startState = "error"
            tryCompare(page, "reviewEndOnLoad", false)
            verify(!control(page, "rentalEndConfirmation").visible && !control(page, "rentalEnd").visible)
            compare(control(page, "endStub").confirmations, 0)
        }
    }
}
