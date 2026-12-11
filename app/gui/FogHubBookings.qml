import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Layouts 1.3
import FogHubBookings 1.0 as Backend

FogHubPage {
    id: page
    objectName: qsTr("Schedule")
    property var account
    property int pcId
    property string pcName
    property string selectedDay
    property bool ownTab: false
    property int revision: 0
    property var entries: []
    property string notice
    property string rememberedKey
    property bool queuedReset: false
    readonly property var controller: schedule
    readonly property bool signedIn: !!account && account.state === "signedIn"
    readonly property bool activePage: StackView.status === StackView.Active
    readonly property bool ready: signedIn && schedule.loaded && schedule.state === "ready"
    readonly property bool busy: signedIn && ["loading","checking","saving","verifying"].indexOf(schedule.state) >= 0
    readonly property string machineName: (signedIn && schedule.pcName) || pcName || qsTr("PC #%1").arg(pcId)
    readonly property string feedback: statusTextForSchedule()
    entryFocus: !signedIn ? signIn : retry.visible ? retry : !ready ? refresh :
                ownTab ? mineTab : day.visible ? day.control : scheduleTab

    Backend.FogHubBookings {
        id: schedule
        account: page.account
        onChanged: {
            ++page.revision
            Qt.callLater(page.rebuild)
            if (editor.visible && (!page.signedIn || state === "disabled" || error === "changed" || error === "missing"))
                editor.close()
            if (removal.visible && (!page.signedIn || state !== "ready")) removal.close()
        }
        onSaved: function(action) {
            if (!page.signedIn) return
            if (editor.visible) {
                editor.submitted = false
                page.selectedDay = editor.day
                var rows = schedule.allRows
                for (var i = 0; i < rows.length; ++i) {
                    var row = rows[i]
                    if (row.own && (editor.bookingId ? row.id === editor.bookingId :
                            row.startDate === editor.day && row.startTime === page.hourText(editor.hour) &&
                            row.length === editor.lengthHours)) {
                        page.rememberedKey = "booking" + row.id
                        break
                    }
                }
                editor.close()
            }
            if (removal.visible) removal.close()
            page.notice = action === "removed" ? qsTr("Booking cancelled.") : qsTr("Booking saved.")
            Qt.callLater(page.rebuild)
            Qt.callLater(page.focusRows)
        }
    }

    function load() {
        if (activePage && signedIn && pcId > 0 && (schedule.pcId !== pcId || schedule.state === "idle")) schedule.load(pcId)
    }
    StackView.onActivated: Qt.callLater(load)
    onActivePageChanged: if (activePage) Qt.callLater(load)
    StackView.onDeactivating: {
        if (editor.visible) { editor.submitted = false; editor.close() }
        if (removal.visible) removal.close()
        schedule.cancel()
    }
    onSignedInChanged: {
        if (!signedIn) {
            notice = rememberedKey = selectedDay = ""
            entries = []
            ownTab = false
        } else Qt.callLater(load)
    }
    onSelectedDayChanged: { queuedReset = true; rememberedKey = notice = ""; Qt.callLater(rebuild) }
    onOwnTabChanged: { queuedReset = true; rememberedKey = ""; Qt.callLater(rebuild) }

    function statusTextForSchedule() {
        if (!signedIn) return qsTr("Sign in to see this PC’s schedule.")
        switch (schedule.state) {
        case "disabled": return qsTr("Bookings are turned off for this PC.")
        case "loading": return qsTr("Loading schedule…")
        case "checking": return qsTr("Checking the selected time…")
        case "saving": return qsTr("Updating the booking…")
        case "verifying": return qsTr("Checking the updated schedule…")
        case "uncertain": return qsTr("FogHub hasn’t confirmed the change. Check the schedule before trying again.")
        }
        switch (schedule.error) {
        case "session": return qsTr("Sign in again to see this schedule.")
        case "missing": return qsTr("This PC or booking is no longer available.")
        case "forbidden": return qsTr("FogHub declined this booking request.")
        case "network": return qsTr("Couldn’t reach FogHub. Check your connection and try again.")
        case "invalid": return qsTr("FogHub returned incomplete schedule information.")
        case "service": return qsTr("FogHub is unavailable. Try again later.")
        case "limited": return qsTr("Too many requests. Try again later.")
        case "changed": return qsTr("The booking changed. Check the updated schedule.")
        case "slot": return qsTr("That time is no longer available. Choose another time.")
        case "validation": return qsTr("Check the date, start time and duration.")
        case "unconfirmed": return qsTr("The updated schedule does not confirm the requested change.")
        }
        if (notice) return notice
        return ready && !schedule.canCreate ? qsTr("You can view this schedule. New bookings are unavailable.") : ""
    }
    function hourText(hour) {
        return hour === 24 ? "24:00" : ("0" + hour).slice(-2) + ":00"
    }
    function exactTime(time, stamp) {
        return stamp && stamp.slice(-2) !== "00" ? stamp.slice(-8) : time
    }
    function interval(row, clipDate) {
        var start = exactTime(row.startTime, row.startStamp)
        var end = exactTime(row.endTime, row.endStamp)
        if (clipDate) {
            if (row.startDate < clipDate) start = "00:00"
            if (row.endDate > clipDate) end = "24:00"
        } else if (row.endDate !== row.startDate) end = day.label(row.endDate) + ", " + end
        return start + " – " + end
    }
    function collect() {
        var result = [], freeStart = -1
        if (!ownTab && selectedDay) {
            for (var hour = 0; hour <= 24; ++hour) {
                var open = hour < 24 && schedule.slotAvailable(0, selectedDay, hour, 1)
                if (open && freeStart < 0) freeStart = hour
                if (!open && freeStart >= 0) {
                    result.push({key: "free" + freeStart, free:true, hour:freeStart, sort:selectedDay + hourText(freeStart),
                                 title:hourText(freeStart) + " – " + hourText(hour), detail:qsTr("Available")})
                    freeStart = -1
                }
            }
        }
        var rows = schedule.allRows
        for (var i = 0; i < rows.length; ++i) {
            var row = rows[i]
            if (ownTab ? !row.own : row.startDate > selectedDay || row.endDate < selectedDay ||
                                    (row.endDate === selectedDay && exactTime(row.endTime, row.endStamp) === "00:00")) continue
            var owner = row.own ? qsTr("Your booking") : qsTr("Reserved")
            if (row.own && row.status !== 1 && row.statusText) owner += " · " + row.statusText
            result.push({key:"booking" + row.id, free:false, data:row, sort:row.startDate + row.startTime,
                         title:interval(row, ownTab ? "" : selectedDay), detail:owner, date:row.startDate})
        }
        result.sort(function(a,b) { return a.sort < b.sort ? -1 : a.sort > b.sort ? 1 : 0 })
        return result
    }
    function rebuild() {
        if (!ready) return
        if (!schedule.firstDate || schedule.firstDate > schedule.lastDate) selectedDay = ""
        else if (!selectedDay || selectedDay < schedule.firstDate || selectedDay > schedule.lastDate)
            selectedDay = schedule.firstDate
        var previous = entries[list.currentIndex]
        var key = rememberedKey || (!queuedReset && previous ? previous.key : "")
        var oldY = list.contentY, oldIndex = list.currentIndex
        var result = collect()
        entries = result
        var index = -1
        for (var i = 0; key && i < result.length; ++i) if (result[i].key === key) { index = i; break }
        list.currentIndex = index >= 0 ? index : result.length ? Math.max(0, Math.min(queuedReset ? 0 : oldIndex, result.length - 1)) : -1
        list.forceLayout()
        if (rememberedKey && index >= 0) list.positionViewAtIndex(index, ListView.Contain)
        else if (queuedReset) list.positionViewAtBeginning()
        else list.contentY = Math.max(list.originY, Math.min(list.originY + list.contentHeight - list.height, oldY))
        queuedReset = false
        rememberedKey = ""
    }
    function activate(index, button) {
        var entry = entries[index]
        if (!ready || !entry || editor.visible || removal.visible) return
        rememberedKey = entry.key
        list.currentIndex = index
        notice = ""
        if (entry.free && schedule.canCreate) editor.show(0, selectedDay, entry.hour, 1, button)
        else if (!entry.free && entry.data.editable) {
            var row = entry.data
            var wholeHour = row.startTime.slice(-2) === "00" && (!row.startStamp || row.startStamp.slice(-2) === "00")
            editor.show(row.id, row.startDate, wholeHour ? Number(row.startTime.slice(0, 2)) : -1,
                        row.length, button, day.label(row.startDate) + ", " + interval(row))
        }
    }
    function confirmRemove(entry) {
        if (!ready || !entry || entry.free || !entry.data.editable || removal.visible || !schedule.beginEdit(entry.data.id)) return
        rememberedKey = entry.key
        notice = ""
        removal.booking = entry.data
        removal.open()
    }
    function focusRows() {
        if (!activePage || !ready || editor.visible || removal.visible) return
        if (list.count) list.forceActiveFocus(Qt.TabFocusReason)
        else if (entryFocus) entryFocus.forceActiveFocus(Qt.TabFocusReason)
    }

    FogHubBookingEditor {
        id: editor
        controller: schedule
        revision: page.revision
        machineName: page.machineName
        feedback: page.feedback
        onAbandonedCheck: {
            schedule.cancel()
            page.load()
        }
        onClosed: Qt.callLater(page.focusRows)
    }
    Popup {
        id: removal
        objectName: "bookingCancelDialog"
        property var booking: null
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(440, parent ? Math.max(1, parent.width - 24) : 440)
        height: Math.min(parent ? Math.max(1, parent.height - 24) : 400, box.implicitHeight + 2 * padding)
        padding: width < 380 ? 14 : 22
        modal: true
        focus: true
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        Overlay.modal: Rectangle { color: "#99000000" }
        background: Rectangle { color: "#1B1D22"; border.color: "#50545C"; radius: 12 }
        onOpened: keep.forceActiveFocus(Qt.TabFocusReason)
        onClosed: { booking = null; Qt.callLater(page.focusRows) }
        contentItem: ColumnLayout {
            id: box
            spacing: 12
            Text {
                Layout.fillWidth: true
                text: qsTr("Cancel your booking?")
                font.pixelSize: 23; font.weight: Font.Bold; color: "#FFFFFF"; wrapMode: Text.Wrap
            }
            Text {
                objectName: "bookingCancelSummary"
                Layout.fillWidth: true
                text: removal.booking ? [page.machineName, day.label(removal.booking.startDate) + ", " + page.interval(removal.booking),
                                         qsTr("Moscow time (MSK)")].join("\n") : ""
                textFormat: Text.PlainText
                font.pixelSize: 16; color: "#DFE4E8"; wrapMode: Text.Wrap
            }
            RowLayout {
                Layout.fillWidth: true
                FogHubButton {
                    id: keep
                    objectName: "bookingKeep"
                    Layout.fillWidth: true
                    text: qsTr("Keep booking")
                    onClicked: removal.close()
                    KeyNavigation.right: remove
                }
                FogHubButton {
                    id: remove
                    objectName: "bookingConfirmCancel"
                    Layout.fillWidth: true
                    text: qsTr("Cancel booking")
                    onClicked: {
                        if (!page.ready || !removal.visible || !removal.booking) return
                        var id = removal.booking.id
                        removal.close()
                        schedule.remove(id)
                    }
                    KeyNavigation.left: keep
                }
            }
        }
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.topMargin: Math.min(page.gutter, 20)
        anchors.leftMargin: Math.max(page.gutter, (page.width - 780) / 2)
        anchors.rightMargin: anchors.leftMargin
        anchors.bottomMargin: Math.min(page.gutter, 16)
        spacing: 10
        RowLayout {
            Layout.fillWidth: true
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 2
                Text {
                    objectName: "bookingPc"
                    Layout.fillWidth: true
                    text: page.machineName
                    textFormat: Text.PlainText
                    font.pixelSize: page.width < 600 ? 25 : 31
                    font.weight: Font.Bold; color: "#FFFFFF"; elide: Text.ElideRight
                }
                Text { text: qsTr("Moscow time (MSK)"); font.pixelSize: 15; color: "#BCBEC5" }
            }
            FogHubRefreshButton {
                id: refresh
                objectName: "bookingRefresh"
                visible: page.signedIn
                enabled: !page.busy
                onClicked: { page.notice = ""; schedule.refresh() }
                KeyNavigation.down: page.ready ? (page.ownTab ? mineTab : scheduleTab) : retry
            }
        }
        RowLayout {
            Layout.fillWidth: true
            visible: page.ready
            FogHubButton {
                id: scheduleTab
                objectName: "bookingSchedule"
                Layout.fillWidth: true
                text: qsTr("Day schedule")
                accent: !page.ownTab
                onClicked: page.ownTab = false
                KeyNavigation.right: mineTab
                KeyNavigation.down: day.visible ? day.control : null
                KeyNavigation.up: refresh
            }
            FogHubButton {
                id: mineTab
                objectName: "bookingMine"
                Layout.fillWidth: true
                text: qsTr("My bookings")
                accent: page.ownTab
                onClicked: page.ownTab = true
                KeyNavigation.left: scheduleTab
                KeyNavigation.up: refresh
                KeyNavigation.down: page.ownTab ? list : day.control
            }
        }
        FogHubBookingDay {
            id: day
            Layout.fillWidth: true
            visible: page.ready && !page.ownTab && count > 0
            date: page.selectedDay
            firstDate: schedule.firstDate
            lastDate: schedule.lastDate
            above: scheduleTab
            below: list
            onSelected: function(value) {page.selectedDay = value}
        }
        Text {
            objectName: "bookingFeedback"
            Layout.fillWidth: true
            text: page.feedback
            visible: !!text
            font.pixelSize: 15
            color: schedule.error || schedule.state === "uncertain" ? "#F8BF55" : page.notice ? "#83EACE" : "#BCBEC5"
            wrapMode: Text.Wrap
        }
        FogHubButton {
            id: signIn
            objectName: "bookingSignIn"
            visible: !page.signedIn
            text: qsTr("Sign in")
            accent: true
            onClicked: stackView.push("qrc:/gui/FogHubProfile.qml", {returnAfterSignIn:true})
        }
        FogHubButton {
            id: retry
            objectName: "bookingRetry"
            visible: page.signedIn && (schedule.state === "error" || schedule.state === "uncertain")
            text: schedule.state === "uncertain" ? qsTr("Check schedule") : qsTr("Retry")
            accent: true
            onClicked: { page.notice = ""; schedule.refresh() }
        }
        Text {
            Layout.fillWidth: true
            visible: page.ready && !list.count
            text: page.ownTab ? qsTr("You have no bookings on this PC.") : qsTr("No booking times on this day.")
            font.pixelSize: 15; color: "#BCBEC5"; wrapMode: Text.Wrap
        }
        ListView {
            id: list
            objectName: "bookingSlots"
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: page.ready
            model: page.entries
            clip: true
            spacing: 6
            activeFocusOnTab: true
            boundsBehavior: Flickable.StopAtBounds
            highlightMoveDuration: 0
            ScrollBar.vertical: ScrollBar {}
            Keys.onReturnPressed: page.activate(currentIndex, list)
            Keys.onEnterPressed: page.activate(currentIndex, list)
            Keys.onRightPressed: if (currentItem && currentItem.cancelButton.visible) currentItem.cancelButton.forceActiveFocus(Qt.TabFocusReason)
            Keys.onUpPressed: function(event) {
                if (currentIndex <= 0) (page.ownTab ? mineTab : day.control).forceActiveFocus(Qt.TabFocusReason)
                else event.accepted = false
            }
            delegate: AbstractButton {
                id: slot
                property alias cancelButton: cancel
                readonly property var entry: modelData
                readonly property bool editable: !entry.free && entry.data.editable
                objectName: entry.free ? "bookingFree" + entry.hour : editable ? "bookingEdit" + entry.data.id : "bookingReserved" + entry.data.id
                width: list.width - (list.contentHeight > list.height ? 8 : 0)
                height: row.implicitHeight + 18
                hoverEnabled: true
                focusPolicy: Qt.NoFocus
                Accessible.name: [entry.title, entry.detail, page.ownTab ? day.label(entry.date) : ""].filter(Boolean).join(", ")
                onClicked: page.activate(index, list)
                background: Rectangle {
                    radius: 8
                    color: slot.hovered && (slot.editable || slot.entry.free && schedule.canCreate) ? "#33373F" : "#282B31"
                    border.width: list.activeFocus && index === list.currentIndex ? 2 : 0
                    border.color: "#83EACE"
                }
                contentItem: RowLayout {
                    id: row
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 10
                    spacing: 6
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 1
                        Text {
                            Layout.fillWidth: true
                            visible: page.ownTab
                            text: page.ownTab && slot.entry.date ? day.label(slot.entry.date) : ""
                            font.pixelSize: 13; color: "#BCBEC5"; wrapMode: Text.Wrap
                        }
                        Text {
                            Layout.fillWidth: true
                            text: slot.entry.title
                            font.pixelSize: 17; font.weight: Font.DemiBold; color: "#FFFFFF"; wrapMode: Text.Wrap
                        }
                        Text {
                            Layout.fillWidth: true
                            text: slot.entry.detail
                            textFormat: Text.PlainText
                            font.pixelSize: 14; color: slot.entry.free || slot.entry.data.own ? "#83EACE" : "#F1C887"
                            wrapMode: Text.Wrap
                        }
                    }
                    Text {
                        visible: slot.editable || (slot.entry.free && schedule.canCreate)
                        text: slot.editable ? qsTr("Edit") : qsTr("Book")
                        color: "#83EACE"; font.pixelSize: 14
                    }
                    FogHubButton {
                        id: cancel
                        objectName: slot.editable ? "bookingCancel" + slot.entry.data.id : ""
                        visible: slot.editable
                        text: qsTr("Cancel")
                        Accessible.name: qsTr("Cancel booking") + " · " + slot.entry.title
                        onClicked: { list.currentIndex = index; page.confirmRemove(slot.entry) }
                        Keys.onLeftPressed: slot.forceActiveFocus(Qt.TabFocusReason)
                        KeyNavigation.up: page.ownTab ? mineTab : day.control
                    }
                }
            }
        }
        Item { Layout.fillHeight: true; visible: !list.visible }
    }
}
