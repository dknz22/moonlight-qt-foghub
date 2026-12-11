import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Window 2.2
import QtTest 1.2
import FogHubAccount 1.0 as Accounts
import FogHubHistory 1.0 as History

Item {
    id: harness
    width: 900
    height: 630
    History.FogHubHistory { id: history; account: Accounts.FogHubAccount }
    StackView {
        id: browser
        anchors.fill: parent
        Keys.onEscapePressed: pop()
    }
    QtObject {
        id: stackView
        function push(path, options) {
            return browser.push(Qt.resolvedUrl("../../app/gui/" + path.split("/").pop()), options)
        }
        function pop() { return browser.pop() }
    }
    TestCase {
        name: "ReviewRoute"
        when: windowShown

        function init() {
            Accounts.FogHubAccount.state = "signedIn"
            history.detail = ({})
            history.detailLoads = 0
            history.detailError = ""
            history.deferLoads = false
            history.suppliedRows = [{id: 710, pc_id: 17, pc_name: "Test PC", game_id: 9, game_name: "Test game",
                                     status: 2, income_gamer: 1800, has_review: false}]
        }
        function cleanup() {
            browser.clear(StackView.Immediate)
            Accounts.FogHubAccount.state = "signedIn"
        }
        function control(name) {
            var item = findChild(browser.currentItem, name)
            verify(!!item, name)
            return item
        }
        function widths() { return [{tag:"desktop", width:900}, {tag:"narrow", width:360}] }
        function openDetail(width) {
            harness.Window.window.width = harness.width = width
            harness.Window.window.height = harness.height = 630
            stackView.push("FogHubSessionDetail.qml", {history:history, sessionId:710, pcId:17})
            tryCompare(browser, "busy", false)
        }
        function click(name) {
            var item = control(name)
            verify(item.enabled && item.visible, name)
            item.forceActiveFocus()
            harness.update()
            waitForRendering(harness)
            mouseClick(item)
            wait(0)
        }
        function openEditor(width, rating, message, reply) {
            history.suppliedRows[0].has_review = rating > 0
            openDetail(width)
            compare(control("historyReview").text, rating ? "Edit review" : "Rate PC")
            click("historyReview")
            tryCompare(browser, "depth", 2)
            tryCompare(browser, "busy", false)
            var stub = control("reviewStub")
            compare(stub.loads, 1)
            compare(stub.sessionId, 710)
            compare(stub.pcId, 17)
            stub.respond(rating, message, reply)
            tryCompare(control("reviewStar" + (rating || 1)), "activeFocus", true)
            return stub
        }

        function test_create_data() { return widths() }
        function test_create(data) {
            var stub = openEditor(data.width, 0, "", "")
            click("reviewSave")
            verify(control("reviewRatingError").visible)
            compare(stub.saves, 0)
            keyClick(Qt.Key_Right)
            compare(stub.rating, 2)
            tryCompare(control("reviewStar2"), "activeFocus", true)
            keyClick(Qt.Key_Down)
            var field = control("reviewComment")
            tryCompare(field, "activeFocus", true)
            keyClick(Qt.Key_T)
            field.insert(field.length, " 🎮")
            compare(stub.comment, "t 🎮")
            compare(control("reviewCounter").text, "3 / 2000")
            keyClick(Qt.Key_Down)
            tryCompare(control("reviewSave"), "activeFocus", true)
            keyClick(Qt.Key_Return)
            tryCompare(stub, "saves", 1)
            verify(!control("reviewSave").enabled)
            history.suppliedRows[0].has_review = true
            history.deferLoads = true
            stub.finishSaved()
            tryCompare(browser, "depth", 1)
            verify(history.detailBusy)
            history.finishDetail()
            tryCompare(browser, "busy", false)
            compare(history.detailLoads, 2)
            compare(control("historyReview").text, "Edit review")
            tryCompare(control("historyReview"), "activeFocus", true)
        }

        function test_editCancel_data() { return widths() }
        function test_editCancel(data) {
            var stub = openEditor(data.width, 4, "Old comment", "<b>Owner reply</b>")
            var answer = control("reviewAnswer")
            compare(answer.textFormat, Text.PlainText)
            compare(answer.text, "<b>Owner reply</b>")
            verify(answer.visible)
            click("reviewStar3")
            var field = control("reviewComment")
            compare(field.text, "Old comment")
            field.text = "Changed locally"
            compare(stub.rating, 3)
            compare(stub.comment, "Changed locally")
            field.forceActiveFocus()
            keyClick(Qt.Key_Down)
            keyClick(Qt.Key_Down)
            tryCompare(control("reviewCancel"), "activeFocus", true)
            compare(stub.saves, 0)
            keyClick(Qt.Key_Return)
            tryCompare(browser, "depth", 1)
            tryCompare(browser, "busy", false)
            compare(history.detailLoads, 1)
            tryCompare(control("historyReview"), "activeFocus", true)
        }

        function test_conflicts_data() { return widths() }
        function test_conflicts(data) {
            var stub = openEditor(data.width, 3, "Original", "")
            click("reviewStar4")
            var field = control("reviewComment")
            field.text = "My edits"
            click("reviewSave")
            stub.savedRating = 5
            stub.ratingConflict = true
            stub.state = "ready"
            tryCompare(control("reviewUseSaved"), "activeFocus", true)
            keyClick(Qt.Key_Return)
            compare(stub.rating, 5)
            compare(field.text, "My edits")
            compare(stub.saves, 1)
            stub.savedComment = "Remote edits"
            stub.commentConflict = true
            wait(0)
            click("reviewSave")
            compare(stub.saves, 2)
            compare(stub.comment, "My edits")
            compare(browser.depth, 2)
        }

        function test_checkAfterAmbiguousSave() {
            var stub = openEditor(360, 3, "Old", "")
            control("reviewComment").text = "Updated"
            click("reviewSave")
            stub.state = "uncertain"
            verify(!control("reviewSave").enabled)
            verify(!control("reviewComment").enabled)
            compare(control("reviewRetry").text, "Check review")
            click("reviewRetry")
            compare(stub.refreshes, 1)
            compare(stub.saves, 1)
            compare(control("reviewComment").text, "Updated")
            stub.error = "network"
            stub.state = "ready"
            verify(control("reviewFeedback").text.indexOf("connection") >= 0)
            compare(control("reviewComment").text, "Updated")
            stub.commentError = true
            stub.error = "comment"
            verify(control("reviewSave").enabled)
            keyClick(Qt.Key_Escape)
            tryCompare(browser, "depth", 1)
        }

        function test_initialErrorAndAbandonedSave() {
            openDetail(900)
            click("historyReview")
            tryCompare(browser, "busy", false)
            var stub = control("reviewStub")
            stub.error = "network"
            stub.state = "error"
            verify(!control("reviewSave").visible)
            tryCompare(control("reviewRetry"), "activeFocus", true)
            keyClick(Qt.Key_Return)
            compare(stub.refreshes, 1)
            compare(stub.saves, 0)
            stub.respond(4, "Saved", "")
            click("reviewSave")
            compare(stub.saves, 1)
            click("reviewCancel")
            tryCompare(browser, "busy", false)
            compare(browser.depth, 1)
            compare(history.detailLoads, 1)
            Accounts.FogHubAccount.reviewSaved(711, 17)
            compare(history.detailLoads, 1)
            Accounts.FogHubAccount.reviewSaved(710, 17)
            compare(history.detailLoads, 2)
            compare(browser.depth, 1)
        }

        function test_unicodeAndInactiveSession() {
            var stub = openEditor(360, 0, "", "")
            var field = control("reviewComment")
            var emojis = new Array(2000).join("🎮")
            field.text = emojis + "!"
            compare(stub.commentLength, 2000)
            field.insert(0, "x")
            compare(field.text, emojis + "!")
            compare(stub.commentLength, 2000)
            field.text = ""
            field.text = emojis + "🎮🎮"
            compare(stub.commentLength, 2000)
            compare(stub.comment, emojis + "🎮")
            Accounts.FogHubAccount.state = "signedOut"
            verify(!field.visible)
            compare(field.text, "")
            verify(!control("reviewSave").visible)
            verify(control("reviewCancel").enabled)
        }

        function test_activeSessionHasNoReviewAction() {
            history.suppliedRows[0].status = 1
            openDetail(900)
            verify(!control("historyReview").visible)
            verify(control("historyActiveRental").visible)
        }
    }
}
