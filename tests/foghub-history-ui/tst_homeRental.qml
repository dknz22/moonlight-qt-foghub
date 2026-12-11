import QtQuick 2.9
import QtTest 1.2
import FogHubAccount 1.0 as Accounts
import "../../app/gui" as Gui

Item {
    width: 350; height: 300
    Component { id: fixture; Gui.FogHubHomeRental { width: 270; pcId: 94; account: Accounts.FogHubAccount } }
    TestCase {
        name: "HomeRental"
        when: windowShown
        function test_choices() {
            var footer = createTemporaryObject(fixture, parent)
            var terms = findChild(footer, "quoteStub")
            var pair = findChild(footer, "pairingStub")
            pair.savedHost = true
            footer.reload()
            compare(terms.requestedPc, 94)
            verify(terms.hint)
            terms.resume = true
            terms.requiresPin = false
            terms.respond("ready", "PC", 100, 100, 60, 0)
            var primary = findChild(footer, "homeRentalPrimary")
            var fresh = findChild(footer, "homeRentalFresh")
            verify(primary.visible && fresh.visible)
            compare(primary.text, "Continue")
            terms.resume = false
            terms.requiresPin = true
            verify(!primary.visible && fresh.visible)
            terms.setActive(123)
            verify(primary.visible && !fresh.visible)
            compare(primary.text, "Return to session")
            compare(terms.confirmations, 0)
        }
    }
}
