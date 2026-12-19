import QtQuick 2.9
import QtQuick.Controls 2.5
import QtTest 1.2
import "../../app/gui" as Gui

Item {
    width: 1100
    height: 610
    QtObject {
        id: owner
        property string state: "signedIn"
        signal rentalEnded(int session, int pc)
    }
    StackView {
        id: stackView
        height: parent.height
        initialItem: Item {}
    }
    Component {
        id: apps
        Gui.AppView {
            objectName: "testPC"
            showGames: true
            rentalAccount: owner
            rentalSessionId: 456
            rentalPcId: 123
        }
    }

    TestCase {
        name: "AppRental"
        when: windowShown
        function cleanup() {
            tryCompare(stackView, "busy", false)
            if (stackView.depth > 1) stackView.pop(null, StackView.Immediate)
        }
        function test_apps_data() {
            return [{tag:"narrow", size:340}, {tag:"wide", size:1100}]
        }
        function test_apps(data) {
            stackView.width = data.size
            var page = stackView.push(apps, {fogHubRental:true}, StackView.Immediate)
            tryCompare(page, "count", 2)
            tryCompare(page, "currentIndex", 0)
            var tile = page.currentItem
            verify(tile.endTile)
            var closer = findChild(page, "endStub")
            var dialog = findChild(page, "rentalEndConfirmation")
            mouseClick(tile)
            tryCompare(dialog, "opened", true)
            compare(dialog.offer.name, "testPC")
            compare(dialog.offer.session, 456)
            compare(dialog.offer.pc, 123)
            keyClick(Qt.Key_Escape)
            tryCompare(dialog, "visible", false)
            compare(closer.confirmations, 0)
            tryCompare(page, "activeFocus", true)
            keyClick(Qt.Key_Return)
            tryCompare(dialog, "opened", true)
            keyClick(Qt.Key_Right)
            keyClick(Qt.Key_Return)
            tryCompare(closer, "confirmations", 1)
            page.reviewEnd()
            compare(closer.confirmations, 1)
            closer.finishPreflight()
            compare(closer.posts, 1)
            tryCompare(dialog, "visible", false)
            closer.state = "uncertain"
            page.reviewEnd()
            compare(closer.statusChecks, 1)
            closer.finishClosed()
            tryCompare(stackView, "depth", 1)
        }
        function test_local() {
            var page = stackView.push(apps, {}, StackView.Immediate)
            tryCompare(page, "count", 1)
            verify(!page.currentItem.endTile)
        }
    }
}
