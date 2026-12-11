import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Window 2.2
import QtTest 1.2

Item {
    id: root
    width: 900
    height: 640
    StackView {
        id: stack
        anchors.fill: parent
        initialItem: Item { objectName: "profile" }
        Keys.onEscapePressed: if (depth > 1) pop()
    }
    TestCase {
        name: "AccessRoute"
        when: windowShown
        function widths() { return [{tag:"normal", w:900}, {tag:"narrow", w:350}] }
        function test_register_data() { return widths() }
        function test_recovery_data() { return widths() }
        function cleanup() {
            if (stack.depth > 1) stack.pop(null, StackView.Immediate)
            if (accessFixture.account.state === "codeRequired") accessFixture.account.cancelCode()
            if (accessFixture.account.state === "signedIn") accessFixture.account.logout()
        }
        function open(mode, w) {
            root.width = w
            root.Window.window.width = w
            stack.push(Qt.resolvedUrl("../../app/gui/FogHubAccess.qml"), {account:accessFixture.account, mode:mode})
            tryCompare(stack, "busy", false)
            compare(stack.depth, 2)
            compare(accessFixture.path(), "")
        }
        function control(name) {
            var item = findChild(stack.currentItem, name)
            verify(item !== null, name)
            return item
        }
        function click(name) {
            var button = control(name)
            button.forceActiveFocus(Qt.TabFocusReason)
            wait(25)
            mouseClick(button, button.width / 2, button.height / 2)
        }
        function enter(name) {
            var button = control(name)
            button.forceActiveFocus(Qt.TabFocusReason)
            keyClick(Qt.Key_Return)
        }
        function test_register(data) {
            open("register", data.w)
            var login = control("accessLogin")
            login.field.forceActiveFocus()
            keyClick("a")
            keyClick(Qt.Key_Return)
            tryCompare(control("accessPassword").field, "activeFocus", true)
            control("accessPassword").text = "password"
            enter("accessSubmit")
            tryCompare(control("accessAgree"), "activeFocus", true)
            compare(accessFixture.path(), "")
            keyClick(Qt.Key_Space)
            click("accessSubmit")
            compare(accessFixture.path(), "/gamer/user/register")
            compare(accessFixture.payload().login, "a")
            verify(accessFixture.payload().only_fh)
            accessFixture.finish(201,{result:"success",registered:true})
            tryCompare(control("accessReturn"), "visible", true)
            compare(control("accessPassword").text, "")
            enter("accessReturn")
            tryCompare(stack, "depth", 1)
            tryCompare(stack, "busy", false)
        }
        function test_recovery(data) {
            open("recover", data.w)
            control("accessLogin").text = "player"
            click("accessSubmit")
            compare(accessFixture.path(), "/gamer/user/restore")
            accessFixture.finish(200,{result:"success"})
            enter("accessEnterToken")
            tryCompare(stack, "depth", 3)
            tryCompare(stack, "busy", false)
            var token = control("accessToken")
            token.text = "https://example.test/reset?token=sample%2Btoken"
            compare(accessFixture.path(), "")
            token.field.forceActiveFocus()
            keyClick(Qt.Key_Return)
            tryCompare(control("accessPassword").field, "activeFocus", true)
            control("accessPassword").text = "password"
            keyClick(Qt.Key_Return)
            compare(accessFixture.payload().token, "sample+token")
            compare(accessFixture.path(), "/gamer/user/change-password")
            accessFixture.finish(200,{result:"success"})
            compare(token.text, "")
            click("accessReturn")
            tryCompare(stack, "depth", 1)
            tryCompare(stack, "busy", false)
        }
        function test_tokenEntryCanGoBackWithoutSending() {
            open("recover", 350)
            enter("accessEnterToken")
            tryCompare(stack, "busy", false)
            compare(stack.depth, 3)
            control("accessToken").text = "fixture"
            keyClick(Qt.Key_Escape)
            tryCompare(stack, "busy", false)
            compare(stack.depth, 2)
            compare(accessFixture.path(), "")
            enter("accessEnterToken")
            tryCompare(stack, "busy", false)
            compare(control("accessToken").text, "")
            compare(accessFixture.path(), "")
        }
        function test_registrationReturnsToProfileForChallenge() {
            open("register", 350)
            control("accessLogin").text = "fixture"
            control("accessPassword").text = "long password"
            control("accessAgree").checked = true
            enter("accessSubmit")
            accessFixture.finish(200,{result:"2fa_required",two_factor_token:"fixture"})
            tryCompare(stack, "depth", 1)
            tryCompare(stack, "busy", false)
            compare(accessFixture.account.state, "codeRequired")
        }
        function test_registrationFocusAndBack() {
            open("register", 350)
            control("accessLogin").field.forceActiveFocus()
            keyClick(Qt.Key_Tab)
            tryCompare(control("accessPassword").field, "activeFocus", true)
            keyClick(Qt.Key_Down)
            tryCompare(control("accessTerms"), "activeFocus", true)
            keyClick(Qt.Key_Down)
            tryCompare(control("accessAgree"), "activeFocus", true)
            keyClick(Qt.Key_Return)
            verify(control("accessAgree").checked)
            keyClick(Qt.Key_Down)
            tryCompare(control("accessReferral").field, "activeFocus", true)
            keyClick(Qt.Key_Escape)
            tryCompare(stack, "depth", 1)
            compare(accessFixture.path(), "")
        }
    }
}
