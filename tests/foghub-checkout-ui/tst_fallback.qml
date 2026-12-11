import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Window 2.2
import QtTest 1.2

Item {
    id: harness
    width: 900
    height: 660
    StackView {
        id: stackView
        anchors.fill: parent
        initialItem: Item { objectName: "balance" }
        Keys.onEscapePressed: if (depth > 1) pop()
    }
    TestCase {
        name: "CheckoutFallback"
        when: windowShown
        readonly property string fixtureUrl: "https://checkout.example.test/касса?sig=%2B%2f&order=sample#pay"

        function control(name) {
            var item = findChild(stackView.currentItem, name)
            verify(!!item, name)
            return item
        }
        function press(name, byMouse) {
            var button = control(name)
            verify(button.visible && button.enabled, name)
            button.forceActiveFocus(Qt.TabFocusReason)
            wait(25)
            if (byMouse) mouseClick(button, button.width / 2, button.height / 2)
            else keyClick(Qt.Key_Return)
        }
        function cleanup() {
            if (stackView.depth > 1) stackView.pop(null, StackView.Immediate)
        }
        function test_checkout_data() {
            return [{tag:"browser-refused-wide",width:900,works:false,amount:500},
                    {tag:"manual-after-os-accepted-narrow",width:350,works:true,amount:500},
                    {tag:"changed-amount-narrow",width:350,works:false,amount:525}]
        }
        function test_checkout(data) {
            harness.width = data.width
            harness.Window.window.width = data.width
            harness.Window.window.requestActivate()
            checkoutFixture.begin()
            checkoutFixture.setBrowser(data.works)
            stackView.push(Qt.resolvedUrl("../../app/gui/FogHubTopUp.qml"), {wallet:checkoutFixture.wallet})
            tryCompare(stackView, "busy", false)
            checkoutFixture.plans()
            tryCompare(control("checkoutContinue"), "enabled", true)
            press("checkoutContinue", false)
            compare(checkoutFixture.posts(), 1)
            checkoutFixture.invoice(data.amount, fixtureUrl)
            tryCompare(control("checkoutOpen"), "visible", true)
            if (data.amount !== 500) {
                compare(checkoutFixture.opens(), 0)
                verify(!control("checkoutFallback").visible)
                verify(!control("checkoutCopy").visible)
                press("checkoutOpen", true)
            }
            tryVerify(function() {return checkoutFixture.opens() === 1})
            if (data.works) {
                verify(!control("checkoutCopy").visible)
                press("checkoutFallback", true)
            }
            var qr = control("checkoutQr")
            tryCompare(qr, "status", Image.Ready)
            verify(qr.width > 0 && qr.width <= harness.width)
            compare(control("checkoutFallbackLink").text, fixtureUrl)
            press("checkoutCopy", false)
            compare(checkoutFixture.copied(), fixtureUrl)
            compare(control("checkoutCopy").text, "Payment link copied")
            checkoutFixture.setBrowser(true)
            press("checkoutOpen", true)
            compare(checkoutFixture.opens(), 2)
            compare(checkoutFixture.posts(), 1)
            keyClick(Qt.Key_Escape)
            tryCompare(stackView, "depth", 1)
            tryCompare(stackView, "busy", false)
            compare(checkoutFixture.wallet.checkoutFallbackLink, "")
            compare(checkoutFixture.wallet.checkoutQrImage, "")
        }
    }
}
