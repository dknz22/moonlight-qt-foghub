import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Window 2.2
import QtTest 1.2
import FogHubAccount 1.0 as Accounts
import "../../app/gui/FogHubApi.js" as Api

Item {
    id: harness
    width: 900
    height: 600
    property bool supported: true
    Component { id: destination; Item { property int pcId; property string pcName; property var account } }
    StackView { id: browser; anchors.fill: parent }
    QtObject {
        id: stackView
        property string requestedPath
        function push(path, options) {
            requestedPath = path
            return browser.push(destination, options)
        }
    }
    TestCase {
        name: "LibraryBookings"
        when: windowShown
        property var originalRequest
        function init() {
            originalRequest = Api.request
            Api.request = function(kind, params, done) {
                compare(kind, "library")
                done(null, {pc:{id:params.id, name:"Test PC", gpu:"", bookingEnabled:harness.supported}, games:[]})
                return {abort:function(){}}
            }
        }
        function cleanup() {
            browser.clear(StackView.Immediate)
            Api.request = originalRequest
        }
        function test_scheduleLink_data() {
            return [{tag:"wide mouse",width:900,enabled:true}, {tag:"narrow keyboard",width:360,enabled:true},
                    {tag:"disabled PC",width:900,enabled:false}]
        }
        function test_scheduleLink(data) {
            harness.Window.window.width = harness.width = data.width
            harness.supported = data.enabled
            var library = browser.push(Qt.resolvedUrl("../../app/gui/FogHubLibrary.qml"), {pcId:93,pcName:"Fallback"})
            tryCompare(browser, "busy", false)
            var link = findChild(library, "librarySchedule")
            verify(!!link, "librarySchedule")
            compare(link.visible, data.enabled)
            if (!data.enabled) return
            var search = findChild(library, "librarySearch")
            search.text = "Portal"
            findChild(library, "rentalTermsButton").forceActiveFocus(Qt.TabFocusReason)
            if (data.width < 600) {
                keyClick(Qt.Key_Right)
                tryCompare(link,"activeFocus",true)
                keyClick(Qt.Key_Return)
            } else {
                harness.update()
                waitForRendering(harness)
                mouseClick(link)
            }
            tryCompare(browser, "depth", 2)
            compare(stackView.requestedPath, "qrc:/gui/FogHubBookings.qml")
            compare(browser.currentItem.pcId, 93)
            compare(browser.currentItem.pcName, "Test PC")
            compare(browser.currentItem.account, Accounts.FogHubAccount)
            tryCompare(browser, "busy", false)
            browser.pop()
            tryCompare(browser, "busy", false)
            compare(search.text, "Portal")
            tryCompare(link, "activeFocus", true)
        }
    }
}
