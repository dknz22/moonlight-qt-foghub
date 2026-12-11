import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Window 2.2
import QtTest 1.2
import FogHubAccount 1.0 as Accounts

Item {
    id: harness
    width: 900; height: 630
    StackView { id: browser; anchors.fill: parent; Keys.onEscapePressed: pop() }
    QtObject {
        id: stackView
        function push(path, options) { return browser.push(Qt.resolvedUrl("../../app/gui/"+path.split("/").pop()), options) }
        function pop() {return browser.pop()}
    }
    TestCase {
        name: "BookingRoute"
        when: windowShown
        function control(root,name) {var item=findChild(root,name); verify(!!item,name); return item}
        function dims() {return [{tag:"wide",width:900,mouse:true},{tag:"narrow",width:360,mouse:false}]}
        function open(data) {
            harness.Window.window.width=harness.width=data.width
            harness.Window.window.height=harness.height=data.width===360 ? 544 : 630
            var page=stackView.push("FogHubBookings.qml",{pcId:17,pcName:"Fallback PC",account:Accounts.FogHubAccount})
            tryCompare(browser,"busy",false)
            tryCompare(page.controller,"loads",1)
            page.controller.respond()
            tryCompare(page,"selectedDay","2026-12-09")
            return page
        }
        function press(item, mouse) {
            verify(item.enabled && item.visible,item.objectName)
            item.forceActiveFocus(Qt.TabFocusReason)
            harness.update(); waitForRendering(harness)
            if(mouse) mouseClick(item)
            else keyClick(Qt.Key_Return)
            wait(0)
        }
        function cleanup() {
            browser.clear(StackView.Immediate)
            Accounts.FogHubAccount.state="signedIn"
        }
        function test_create_data() {return dims()}
        function test_create(data) {
            var page=open(data), api=page.controller
            var list=control(page,"bookingSlots")
            tryCompare(list,"count",6)
            tryVerify(function(){return !!findChild(list,"bookingFree10")})
            var free=control(list,"bookingFree10")
            press(free,data.mouse)
            var editor=control(page,"bookingEditor")
            tryCompare(editor,"opened",true)
            compare(editor.day,page.selectedDay)
            compare(editor.hour,10)
            compare(editor.maxHours,2)
            verify(editor.hours.indexOf(12)<0 && editor.hours.indexOf(17)<0)
            var length=control(editor.contentItem,"bookingLength")
            length.forceActiveFocus(Qt.TabFocusReason)
            keyClick(Qt.Key_Right)
            compare(editor.lengthHours,2)
            var tomorrow=control(editor.contentItem,"bookingEditorNextDay")
            press(tomorrow,data.mouse)
            compare(editor.day,"2026-12-10")
            verify(editor.hours.indexOf(0)<0,"previous night’s booking blocks midnight")
            press(control(editor.contentItem,"bookingSave"),data.mouse)
            compare(api.saves,1); compare(api.request.date,"2026-12-10"); compare(api.request.hour,10)
            compare(api.request.length,2)
            verify(!control(editor.contentItem,"bookingSave").enabled)
            api.finish("created")
            tryCompare(editor,"visible",false)
            tryCompare(page,"selectedDay","2026-12-10")
            tryVerify(function(){return page.entries.some(function(e){return e.data && e.data.id===100})})
            tryVerify(function(){return list.currentItem && list.currentItem.objectName==="bookingEdit100"})
        }
        function test_ownEditAndCancel_data() {return dims()}
        function test_ownEditAndCancel(data) {
            var page=open(data), api=page.controller
            press(control(page,"bookingMine"),data.mouse)
            var list=control(page,"bookingSlots")
            tryCompare(list,"count",2)
            press(control(list,"bookingEdit51"),data.mouse)
            var editor=control(page,"bookingEditor")
            tryCompare(editor,"opened",true)
            compare(editor.hour,17)
            verify(editor.hours.indexOf(17)>=0,"the original booking can keep its own start")
            verify(editor.hours.indexOf(12)<0)
            press(control(editor.contentItem,"bookingEditorNextDay"),data.mouse)
            var length=control(editor.contentItem,"bookingLength")
            length.forceActiveFocus(Qt.TabFocusReason); keyClick(Qt.Key_Right)
            press(control(editor.contentItem,"bookingSave"),data.mouse)
            compare(api.request.id,51); compare(api.request.length,2)
            api.finish("updated")
            tryCompare(editor,"visible",false)
            var remove=control(list,"bookingCancel51")
            press(remove,data.mouse)
            var dialog=control(page,"bookingCancelDialog"), keep=control(dialog.contentItem,"bookingKeep")
            tryCompare(keep,"activeFocus",true)
            var summary=control(dialog.contentItem,"bookingCancelSummary").text
            verify(summary.indexOf("Schedule PC")>=0 && summary.indexOf("17:00")>=0 && summary.indexOf("19:00")>=0)
            verify(summary.indexOf("MSK")>=0)
            keyClick(Qt.Key_Return)
            tryCompare(dialog,"visible",false)
            compare(api.removes,0)
            press(remove,data.mouse)
            tryCompare(keep,"activeFocus",true)
            keyClick(Qt.Key_Right)
            var yes=control(dialog.contentItem,"bookingConfirmCancel")
            tryCompare(yes,"activeFocus",true)
            if (data.mouse) mouseDoubleClickSequence(yes)
            else {keyClick(Qt.Key_Return); keyClick(Qt.Key_Return)}
            compare(api.removes,1); compare(api.request.id,51)
            api.finish("removed")
            tryCompare(list,"count",1)
            verify(page.feedback.indexOf("cancelled")>=0)
        }
        function test_unavailableAndRecovery() {
            var page=open({width:360}),api=page.controller
            api.state="error"; api.error="network"; api.changed()
            verify(!control(page,"bookingSlots").visible)
            press(control(page,"bookingRetry"),false)
            compare(api.refreshes,1)
            api.canCreate=false; api.respond()
            var list=control(page,"bookingSlots")
            tryCompare(list,"count",6)
            list.currentIndex=0; list.forceActiveFocus(Qt.TabFocusReason); keyClick(Qt.Key_Return)
            var editor=control(page,"bookingEditor")
            verify(!editor.visible)
            api.canCreate=true; api.ready()
            keyClick(Qt.Key_Return)
            tryCompare(editor,"opened",true)
            press(control(editor.contentItem,"bookingSave"),false)
            api.error="slot"; api.errorField="time"; api.state="ready"; api.changed()
            tryCompare(control(editor.contentItem,"bookingHour"),"activeFocus",true)
            verify(control(editor.contentItem,"bookingEditorFeedback").text.indexOf("available")>=0)
            api.state="uncertain"; api.changed()
            verify(!control(editor.contentItem,"bookingSave").enabled)
            press(control(editor.contentItem,"bookingDiscard"),false)
            press(control(page,"bookingRetry"),false)
            compare(api.saves,1); compare(api.refreshes,2)
            api.ready()
            Accounts.FogHubAccount.state="signedOut"
            verify(control(page,"bookingSignIn").visible)
            verify(!control(page,"bookingSlots").visible)
        }
        function test_emptyScheduleAndChangedHours() {
            var page=open({width:360}),api=page.controller
            api.allRows=[]
            api.changed()
            tryVerify(function(){return page.entries.length===1})
            compare(page.entries[0].title,"10:00 – 24:00")
            var list=control(page,"bookingSlots")
            tryVerify(function(){return !!findChild(list,"bookingFree10")})
            press(control(list,"bookingFree10"),false)
            var editor=control(page,"bookingEditor")
            tryCompare(editor,"opened",true)
            press(control(editor.contentItem,"bookingSave"),false)
            api.state="ready"; api.error="changed"; api.changed()
            tryCompare(editor,"visible",false)
            compare(api.saves,1)
            verify(control(page,"bookingFeedback").text.indexOf("changed")>=0)
            press(control(page,"bookingMine"),false)
            tryCompare(list,"count",0)
            press(control(page,"bookingSchedule"),false)
            api.lastDate="2026-12-08"
            api.changed()
            tryCompare(page,"selectedDay","")
            compare(page.entryFocus.objectName,"bookingSchedule")
            verify(page.entryFocus.visible && page.entryFocus.enabled)
        }
        function test_crossMidnightAndSeconds() {
            var page=open({width:360}),api=page.controller
            var exact=api.row(1,"2026-12-09",23,1,false,1)
            var partial=api.row(2,"2026-12-09",23,1,true,1)
            partial.startStamp="09.12.2026 23:00:30"
            partial.endStamp="10.12.2026 00:00:30"
            api.allRows=[exact,partial]; api.changed()
            page.selectedDay="2026-12-10"
            tryVerify(function(){return page.entries.length>0 && page.entries[0].key==="booking2"})
            compare(page.entries[0].title,"00:00 – 00:00:30")
            verify(!page.entries.some(function(item){return item.key==="booking1"}))
            verify(page.entries.some(function(item){return item.key==="free1"}))
            var list=control(page,"bookingSlots")
            tryVerify(function(){return !!findChild(list,"bookingEdit2")})
            press(control(list,"bookingEdit2"),false)
            var editor=control(page,"bookingEditor")
            tryCompare(editor,"opened",true)
            compare(editor.hour,-1)
            verify(!control(editor.contentItem,"bookingSave").enabled)
            var original=control(editor.contentItem,"bookingOriginalInterval").text
            verify(original.indexOf("23:00:30")>=0 && original.indexOf("00:00:30")>=0)
        }
    }
}
