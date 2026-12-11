import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Window 2.2
import QtTest 1.2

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
            var file = path.split("/").pop()
            return browser.push(Qt.resolvedUrl("../../app/gui/" + file), options || {})
        }
        function pop(item) { return item ? browser.pop(item) : browser.pop() }
        function get(index) { return browser.get(index) }
    }
    TestCase {
        name: "HistoryRoute"
        when: windowShown

        function child(item, predicate) {
            if (!item || !item.visible) return null
            if (predicate(item)) return item
            for (var i = 0; i < item.children.length; ++i) {
                var match = child(item.children[i], predicate)
                if (match) return match
            }
            return null
        }
        function button(label) {
            return child(browser.currentItem, function(item) {
                return item.text === label && item.clicked !== undefined
            })
        }
        function activate(item) {
            verify(!!item, "control exists")
            item.forceActiveFocus()
            keyClick(Qt.Key_Return)
            tryCompare(browser, "busy", false)
        }
        function back() {
            keyClick(Qt.Key_Escape)
            tryCompare(browser, "busy", false)
        }
        function test_profileHistory_data() {
            return [{tag: "wide", width: 900}, {tag: "narrow", width: 360}]
        }

        function test_historyAfterRentalEnds_data() { return test_profileHistory_data() }
        function test_repeatFromCompletedHistory_data() { return test_profileHistory_data() }
        function test_repeatFromCompletedHistory(data) {
            harness.Window.window.width = harness.width = data.width
            var shell = stackView.push("FogHubTabs.qml", {currentTab: 2})
            tryVerify(function() {return !!shell.currentPage})
            activate(findChild(browser.currentItem, "profileAllHistory"))
            var historyPage = browser.currentItem
            var history = findChild(historyPage, "historyStub")
            var gameId = data.width === 900 ? 23 : 0
            history.suppliedRows = [{id: 845, pc_id: 37, pc_name: "Earlier PC", game_id: gameId,
                                     game_name: gameId ? "Earlier game" : "", status: 2}]
            historyPage.applyFilters({status: 2})
            var list = child(historyPage, function(item) { return item.positionViewAtIndex && item.count === 1 })
            activate(list)
            var detail = browser.currentItem
            var repeat = findChild(detail, "historyRentAgain")
            activate(repeat)
            tryCompare(browser, "depth", 4)
            var page = browser.currentItem
            var terms = findChild(page, "quoteStub")
            compare(page.previousSessionId, 845)
            compare(page.expectedSessionId, 0)
            compare(terms.requestedSessionId, 0)
            compare(terms.requestedPc, 37)
            compare(terms.requestedGame, gameId)
            compare(terms.confirmations, 0)
            terms.respond("ready", "Current PC", 7500, 15000, 120, 0)
            compare(findChild(page, "rentalPcName").text, "Current PC")
            compare(findChild(page, "rentalGame").text, gameId ? "Earlier game" : "")
            verify(!findChild(page, "rentalMetrics").visible)
            verify(!findChild(page, "rentalSpendBonus").visible)
            compare(findChild(page, "rentalRate").text, "75 ₽/h")
            terms.setActive(846)
            verify(!findChild(page, "rentalStart").visible)
            compare(findChild(page, "rentalSession").text, "Active rental · Session #846")
            compare(terms.confirmations, 0)
            back()
            compare(browser.currentItem, detail)
            tryCompare(repeat, "activeFocus", true)
            back()
            compare(browser.currentItem, historyPage)
            compare(history.lastFilters.status, 2)
            compare(list.currentIndex, 0)
        }
        function test_historyAfterRentalEnds(data) {
            harness.width = harness.Window.window.width = data.width
            var shell = stackView.push("FogHubTabs.qml", {currentTab: 2})
            tryVerify(function() {return !!shell.currentPage})
            activate(findChild(browser.currentItem, "profileAllHistory"))
            var historyPage = browser.currentItem
            var history = findChild(historyPage, "historyStub")
            var sessions = []
            for (var i = 0; i < 50; ++i) {
                sessions.push({id: 750 - i, pc_id: 17, pc_name: "Test PC", game_id: 23, game_name: "Test game",
                               status: 1, date_start: "2026-03-15 12:00", income_gamer: 0})
            }
            history.suppliedRows = sessions
            historyPage.applyFilters({status: 1, pc_id: 17, date_start: "2026-03-01"})
            historyPage.goToPage(2)
            var list = child(historyPage, function(item) { return item.positionViewAtIndex && item.count === 24 })
            verify(!!list)
            list.forceActiveFocus()
            for (i = 0; i < 10; ++i) keyClick(Qt.Key_Down)
            tryCompare(list, "moving", false)
            var chosen = historyPage.displayedRows[list.currentIndex].id
            var oldY = list.contentY
            activate(list)
            var detail = browser.currentItem
            var detailLoads = history.detailLoads
            var pageLoads = history.pageLoads
            sessions[25].status = 2
            history.account.rentalEnded(sessions[25].id, 17)
            compare(history.pageLoads, pageLoads + 1)
            compare(history.detailLoads, detailLoads)
            compare(historyPage.requestedPage, 2)
            compare(history.lastFilters.date_start, "2026-03-01")
            compare(historyPage.displayedRows[list.currentIndex].id, chosen)
            verify(Math.abs(list.contentY - oldY) <= 1)

            var end = findChild(detail, "historyEndRental")
            verify(end.visible)
            end.forceActiveFocus(Qt.TabFocusReason)
            if (data.width === 900) mouseClick(end)
            else keyClick(Qt.Key_Return)
            tryCompare(browser, "depth", 4)
            var route = browser.currentItem
            compare(route.expectedSessionId, chosen)
            compare(route.pcId, 17)
            compare(route.reviewEndOnLoad, true)
            var closer = findChild(route, "endStub")
            var quote = findChild(route, "quoteStub")
            quote.setActive(chosen)
            var review = findChild(route, "rentalEndConfirmation")
            tryCompare(review, "visible", true)
            compare(closer.posts, 0)
            activate(findChild(review, "rentalEndCancel"))
            tryCompare(browser, "depth", 3)
            compare(browser.currentItem, detail)
            tryCompare(end, "activeFocus", true)
            compare(history.detailLoads, detailLoads)
            activate(end)
            tryCompare(browser, "depth", 4)
            route = browser.currentItem
            closer = findChild(route, "endStub")
            findChild(route, "quoteStub").setActive(chosen)
            review = findChild(route, "rentalEndConfirmation")
            tryCompare(review, "visible", true)
            var confirm = findChild(review, "rentalEndConfirm")
            if (data.width === 900) clickControl(confirm)
            else activate(confirm)
            compare(closer.confirmations, 1)
            closer.finishPreflight()
            compare(closer.posts, 1)
            var closed = sessions.filter(function(row) { return row.id === chosen })[0]
            closed.status = 2
            closed.date_end = "2026-03-15 12:30"
            closed.income_gamer = 2250
            history.account.rentalEnded(chosen, 18)
            compare(history.detailLoads, detailLoads, "a different PC cannot refresh this session detail")
            history.deferLoads = true
            closer.finishClosed()
            compare(history.detailLoads, detailLoads + 1)
            tryCompare(browser, "depth", 3)
            compare(browser.currentItem, detail)
            verify(history.detailBusy && history.listBusy)
            tryCompare(browser, "busy", false)
            history.finishDetail()
            history.finishPage()
            compare(detail.record.date_end, closed.date_end)
            compare(detail.record.income_gamer, 2250)
            verify(!end.visible && !findChild(detail, "historyActiveRental").visible)
            tryCompare(button("Sessions on this PC"), "activeFocus", true)
            back()
            compare(browser.currentItem, historyPage)
            verify(!historyPage.displayedRows.some(function(row) { return row.id === chosen }))
            compare(history.lastFilters.status, 1)
            compare(history.lastFilters.pc_id, 17)
            compare(history.currentPage, 2)
            verify(list.activeFocus)
        }

        function test_balanceAfterRentalEnds_data() { return test_profileHistory_data() }
        function test_balanceAfterRentalEnds(data) {
            harness.width = harness.Window.window.width = data.width
            var shell = stackView.push("FogHubTabs.qml", {currentTab: 2})
            tryVerify(function() {return !!shell.currentPage})
            activate(button("Balance"))
            var balance = browser.currentItem
            var wallet = findChild(balance, "walletStub")
            var rows = []
            for (var i = 0; i < 50; ++i)
                rows.push({id: 200 - i, type: 2, type_text: "Rental", date_in: "2026-03-15 12:00", value: -250})
            wallet.suppliedOperations = rows
            balance.operationType = 2
            balance.operationDateFilter = "2026-03-15"
            balance.goToPage(2)
            var list = child(balance, function(item) { return item.positionViewAtIndex && item.count === 24 })
            verify(!!list)
            list.currentIndex = 8
            list.positionViewAtIndex(8, ListView.Beginning)
            var chosen = balance.displayedRows[8].id
            var y = list.contentY
            var origin = list.originY
            var requests = wallet.operationsCalls
            wallet.deferOperations = true
            wallet.suppliedOperations = [{id: 999, type: 2, type_text: "Rental", value: -2000}].concat(rows)
            wallet.account.rentalEnded(700, 17)
            compare(wallet.operationsCalls, requests + 1)
            verify(wallet.operationsBusy)
            wallet.finishOperations()
            compare(wallet.requestedType, 2)
            compare(wallet.requestedDate, "2026-03-15")
            compare(wallet.currentPage, 2)
            compare(wallet.totalCount, 51)
            compare(balance.displayedRows[list.currentIndex].id, chosen)
            verify(Math.abs((list.contentY - list.originY) - (y - origin)) <= 1,
                   "wallet viewport before " + y + "/" + origin + ", after " + list.contentY + "/" + list.originY)
        }
        function checkoutForm(width) {
            harness.width = width
            harness.Window.window.width = width
            var shell = stackView.push("FogHubTabs.qml", {currentTab: 2})
            tryVerify(function() {return !!shell.currentPage})
            activate(button("Balance"))
            var balance = browser.currentItem
            activate(button("Top up balance"))
            tryCompare(browser, "depth", 3)
            var page = browser.currentItem
            var email = findChild(page, "checkoutEmail")
            var submit = findChild(page, "checkoutContinue")
            verify(!!email && !!submit, "receipt email and checkout button are available")
            return {page: page, wallet: page.wallet, balance: balance, email: email, submit: submit}
        }
        function typeAddress(input, value) {
            input.forceActiveFocus()
            keyClick(Qt.Key_A, Qt.ControlModifier)
            keyClick(Qt.Key_Backspace)
            for (var i = 0; i < value.length; i++) keyClick(value.charAt(i))
            compare(input.text, value)
        }
        function clickControl(item) {
            verify(!!item && item.visible && item.enabled, "control can be clicked")
            item.forceActiveFocus()
            wait(0)
            mouseClick(item)
            tryCompare(browser, "busy", false)
        }
        function test_checkout_data() {
            return [{tag: "wide", width: 900, amount: 500},
                    {tag: "wide-changed-price", width: 900, amount: 535},
                    {tag: "narrow", width: 360, amount: 500},
                    {tag: "narrow-changed-price", width: 360, amount: 535}]
        }
        function test_checkout(data) {
            var form = checkoutForm(data.width)
            var wallet = form.wallet
            clickControl(findChild(form.page, "topUpPlan73"))
            typeAddress(form.email, "player@")
            compare(form.submit.enabled, false, "an incomplete domain disables checkout")
            keyClick(Qt.Key_Return)
            compare(wallet.createCalls, 0, "an incomplete domain cannot submit")
            typeAddress(form.email, "player@example.test")
            tryCompare(form.submit, "enabled", true)
            activate(form.submit)
            keyClick(Qt.Key_Return)
            compare(wallet.createCalls, 1, "repeated confirmation while creating has no effect")
            compare(wallet.submittedPlanId, 73)
            compare(wallet.submittedEmail, "player@example.test")
            compare(wallet.openCalls, 0)

            wallet.finishCheckout(data.amount)
            tryVerify(function() {
                var control = findChild(form.page, "checkoutOpen")
                return control && control.visible
            })
            var open = findChild(form.page, "checkoutOpen")
            if (data.amount !== 500) {
                verify(!!child(form.page, function(item) {
                    return typeof item.text === "string" && item.text.indexOf(String(data.amount)) >= 0
                }), "the invoice shows the changed amount")
                wait(100)
                compare(wallet.openCalls, 0, "changed price waits for a new confirmation")
                clickControl(open)
            }
            tryCompare(wallet, "openCalls", 1, 2000, "unchanged price opens once on arrival")
            wallet.checkoutProvider = "robokassa"
            wait(50)
            compare(wallet.openCalls, 1, "updating invoice metadata never reopens it")
            activate(open)
            compare(wallet.openCalls, 2)
            compare(wallet.createCalls, 1, "opening again reuses the invoice")

            var previousLoads = wallet.operationsCalls
            form.balance.account.balanceKopecks = 0
            clickControl(findChild(form.page, "checkoutBalance"))
            tryCompare(browser, "depth", 2)
            compare(browser.currentItem, form.balance)
            tryVerify(function() {return wallet.operationsCalls > previousLoads})
            compare(form.balance.account.balanceKopecks, 12345, "balance was refreshed")
        }
        function test_checkoutLateReply_data() {
            return [{tag: "back-transition", immediate: false}, {tag: "removed", immediate: true}]
        }
        function test_checkoutLateReply(data) {
            var form = checkoutForm(360)
            var wallet = form.wallet
            activate(form.submit)
            compare(wallet.createCalls, 1)
            compare(wallet.submittedEmail, "", "receipt email is optional")
            if (data.immediate) browser.pop(StackView.Immediate)
            else keyClick(Qt.Key_Escape)
            wallet.finishCheckout(100)
            tryCompare(browser, "busy", false)
            compare(browser.currentItem, form.balance)
            wait(100)
            compare(wallet.openCalls, 0, "late reply to a closed form cannot open a browser")
        }
        function test_checkoutHiddenWindow() {
            var form = checkoutForm(900)
            var wallet = form.wallet
            activate(form.submit)
            var window = harness.Window.window
            try {
                window.hide()
                wallet.finishCheckout(100)
                wait(100)
                compare(wallet.openCalls, 0, "a hidden application cannot automatically open the invoice")
            } finally {
                window.show()
                window.requestActivate()
            }
            tryCompare(window, "active", true)
            compare(wallet.openCalls, 0)
            activate(findChild(form.page, "checkoutOpen"))
            compare(wallet.openCalls, 1, "the returning user can open the same invoice")
            compare(wallet.createCalls, 1)
        }
        function test_checkoutUncertain() {
            var form = checkoutForm(360)
            var wallet = form.wallet
            activate(form.submit)
            wallet.checkoutState = "uncertain"
            var balance = findChild(form.page, "checkoutBalance")
            tryVerify(function() {return balance && balance.visible && balance.enabled})
            verify(!form.submit.visible, "an ambiguous result must not invite a second invoice")
            verify(!findChild(form.page, "checkoutOpen").visible)
            var previousLoads = wallet.operationsCalls
            activate(balance)
            tryCompare(browser, "depth", 2)
            compare(browser.currentItem, form.balance)
            tryVerify(function() {return wallet.operationsCalls > previousLoads})
            compare(wallet.createCalls, 1)
            compare(wallet.openCalls, 0)
        }
        function test_checkoutRejectedEmail() {
            var form = checkoutForm(360)
            var wallet = form.wallet
            typeAddress(form.email, "player@example.test")
            activate(form.submit)
            wallet.checkoutState = "invalidEmail"
            tryCompare(form.email, "activeFocus", true)
            compare(form.submit.enabled, false)
            keyClick(Qt.Key_Return)
            compare(wallet.createCalls, 1)
            typeAddress(form.email, "other@example.test")
            tryCompare(form.submit, "enabled", true)
            clickControl(form.submit)
            compare(wallet.createCalls, 2, "a corrected address can be explicitly resubmitted")
            compare(wallet.submittedEmail, "other@example.test")
            compare(wallet.openCalls, 0)
        }
        function test_checkoutMissingPlan() {
            var form = checkoutForm(900)
            var wallet = form.wallet
            var previousLoads = wallet.plansCalls
            activate(form.submit)
            wallet.availablePlans = [wallet.availablePlans[1]]
            wallet.checkoutState = "planGone"
            tryVerify(function() {return wallet.plansCalls > previousLoads})
            tryVerify(function() {return !findChild(form.page, "topUpPlan41")})
            compare(form.submit.enabled, false, "the old price cannot be submitted after a plan change")
            clickControl(findChild(form.page, "topUpPlan73"))
            tryCompare(form.submit, "enabled", true)
            compare(wallet.createCalls, 1, "selection alone cannot issue an invoice")
        }
        function test_checkoutBrowserUnavailable() {
            var form = checkoutForm(900)
            var wallet = form.wallet
            wallet.browserAvailable = false
            activate(form.submit)
            wallet.finishCheckout(100)
            tryCompare(wallet, "openCalls", 1)
            tryVerify(function() {
                var control = findChild(form.page, "checkoutOpen")
                return control && control.visible && control.enabled
            })
            var open = findChild(form.page, "checkoutOpen")
            wallet.browserAvailable = true
            clickControl(open)
            compare(wallet.openCalls, 2)
            compare(wallet.createCalls, 1, "browser failure must not create another invoice")
        }
        function test_profileBalance_data() { return test_profileHistory_data() }
        function test_profileBalance(data) {
            harness.width = data.width
            var shell = stackView.push("FogHubTabs.qml", {currentTab: 2})
            tryVerify(function() {return !!shell.currentPage})
            var balance = button("Balance")
            verify(!!balance, "the balance card opens the wallet")
            activate(balance)
            tryCompare(browser, "depth", 2)
            var walletPage = browser.currentItem
            var topUp = button("Top up balance")
            tryVerify(function() {
                return !!child(walletPage, function(item) { return item.text === "Test deposit" })
            })
            activate(topUp)
            tryCompare(browser, "depth", 3)
            var plansPage = browser.currentItem
            var price = child(plansPage, function(item) { return item.text === "500 ₽" })
            verify(!!price, "available top-up prices are in rubles")
            var tile = price
            while (tile && tile.clicked === undefined) tile = tile.parent
            activate(tile)
            tryVerify(function() {
                return !!child(plansPage, function(item) { return item.text === "550 ₽" })
            }, 2000, "the selected 500-ruble plan credits 550 rubles with its bonus")
            back()
            compare(browser.currentItem, walletPage)
            tryVerify(function() {return topUp.activeFocus})
            activate(topUp)
            tryVerify(function() {
                return !!child(browser.currentItem, function(item) { return item.text === "550 ₽" })
            }, 2000, "reopening the plans keeps the selected amount")
            back()
            back()
            compare(browser.currentItem, shell)
            tryVerify(function() {return balance.activeFocus})
        }
        function test_profileHistory(data) {
            harness.width = data.width
            var shell = stackView.push("FogHubTabs.qml", {currentTab: 2})
            tryVerify(function() {return !!shell.currentPage})
            var historyButton = findChild(browser.currentItem, "profileAllHistory")
            verify(!!historyButton, "signed-in profile opens session history")
            activate(historyButton)
            tryCompare(browser, "depth", 2)
            var historyPage = browser.currentItem
            function listView() {return child(historyPage, function(item) {return item.positionViewAtIndex && item.count > 0})}
            tryVerify(function() {return !!listView()})
            var list = listView()
            compare(list.count, 24)
            for (var i = 0; i < 10; ++i) keyClick(Qt.Key_Down)
            compare(list.currentIndex, 10)
            tryVerify(function() {return list.contentY > 0})
            tryCompare(list, "moving", false)
            var originalY = list.contentY
            activate(list)
            tryCompare(browser, "depth", 3)
            tryVerify(function() {return !!child(browser.currentItem, function(item) {return item.text === "Library PC"})})
            var detail = browser.currentItem
            var resumeRental = findChild(detail, "historyActiveRental")
            verify(!resumeRental.visible, "a completed session has no return action")
            detail.history.detail = Object.assign({}, detail.record, {status: 1, date_end: ""})
            tryCompare(resumeRental, "visible", true)
            waitForRendering(resumeRental)
            if (data.width === 900) clickControl(resumeRental)
            else activate(resumeRental)
            tryCompare(browser, "depth", 4)
            compare(browser.currentItem.pcId, detail.pcId)
            compare(browser.currentItem.expectedSessionId, detail.sessionId)
            compare(browser.currentItem.account, detail.history.account)
            compare(browser.currentItem.reviewEndOnLoad, false)
            back()
            compare(browser.currentItem, detail)
            tryCompare(resumeRental, "activeFocus", true)
            back()
            compare(browser.currentItem, historyPage)
            compare(list.currentIndex, 10)
            verify(Math.abs(list.contentY - originalY) <= 1, "Back preserves the viewport to the nearest pixel")
            verify(list.activeFocus)
            activate(button("Next"))
            compare(list.count, 2)
            activate(list)
            tryCompare(browser, "depth", 3)
            activate(button("Sessions on this PC"))
            tryCompare(browser, "depth", 2)
            compare(list.count, 1)
            activate(button("Filters applied"))
            tryCompare(browser, "depth", 3)
            activate(button("Reset"))
            back()
            compare(list.count, 1, "Back discards the reset draft")
            activate(button("Filters applied"))
            activate(button("Reset"))
            activate(button("Apply"))
            tryCompare(browser, "depth", 2)
            compare(list.count, 24, "Applying the reset restores all sessions")
            back()
            compare(browser.currentItem, shell)
            tryVerify(function() {return historyButton.activeFocus})
        }
        function cleanup() {
            browser.clear(StackView.Immediate)
            harness.Window.window.width = 900
        }
    }
}
