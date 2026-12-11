import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Controls.Material 2.2
import QtQuick.Layouts 1.3

Popup {
    id: editor
    objectName: "bookingEditor"
    property var controller
    property string machineName
    property string feedback
    property int revision
    property var bookingId: 0
    property string day
    property string originalInterval
    property int hour: -1
    property int lengthHours: 1
    property bool submitted: false
    property Item opener
    signal abandonedCheck()
    readonly property bool ready: controller && controller.state === "ready"
    readonly property var hours: {
        var version = revision, result = []
        if (visible && controller && day && ready) {
            for (var i = 0; i < 24; ++i)
                if (controller.slotAvailable(bookingId, day, i, 1)) result.push(i)
        }
        return result
    }
    readonly property int maxHours: {
        var version = revision
        if (!visible || !ready || !day || hour < 0 || hours.indexOf(hour) < 0) return 0
        var low = 1, high = controller.maxLength
        while (low < high) {
            var middle = low + Math.ceil((high - low) / 2)
            if (controller.slotAvailable(bookingId, day, hour, middle)) low = middle
            else high = middle - 1
        }
        return low
    }
    readonly property bool canSave: ready && (!bookingId ? controller.canCreate : true) &&
                                    lengthHours > 0 && lengthHours <= maxHours
    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(484, parent ? Math.max(1, parent.width - 24) : 484)
    height: Math.min(parent ? Math.max(1, parent.height - 24) : 600, content.implicitHeight + 2 * padding)
    padding: width < 380 ? 14 : 22
    modal: true
    focus: true
    Material.theme: Material.Dark
    Material.accent: "#83EACE"
    closePolicy: Popup.CloseOnEscape
    Overlay.modal: Rectangle { color: "#99000000" }
    background: Rectangle { radius: 12; color: "#1B1D22"; border.color: "#50545C" }

    function show(id, date, startHour, length, button, original) {
        if (!ready || !controller.beginEdit(id)) return
        submitted = false
        bookingId = id
        originalInterval = original || ""
        day = date
        hour = startHour
        lengthHours = length
        opener = button
        fields.contentY = 0
        open()
    }
    function chooseDay(value) {
        day = value
        if (hours.indexOf(hour) < 0) hour = hours.length ? hours[0] : -1
        if (maxHours) lengthHours = Math.min(lengthHours, maxHours)
    }
    function save() {
        if (!visible || !canSave) return
        submitted = true
        controller.save(bookingId, day, hour, lengthHours)
    }
    function focusError() {
        if (!visible || !submitted || !ready) return
        if (controller.errorField === "date") dates.control.forceActiveFocus(Qt.TabFocusReason)
        else if (controller.errorField === "time") start.forceActiveFocus(Qt.TabFocusReason)
        else if (controller.errorField === "length") duration.forceActiveFocus(Qt.TabFocusReason)
    }
    onOpened: dates.control.forceActiveFocus(Qt.TabFocusReason)
    onRevisionChanged: if (visible && submitted && controller && controller.errorField) Qt.callLater(focusError)
    onClosed: {
        if (submitted && controller && controller.state === "checking") abandonedCheck()
        submitted = false
        if (opener && opener.visible && opener.enabled) opener.forceActiveFocus(Qt.TabFocusReason)
    }

    contentItem: ColumnLayout {
        id: content
        spacing: 10
        Text {
            Layout.fillWidth: true
            text: editor.bookingId ? qsTr("Edit booking") : qsTr("New booking")
            font.weight: Font.Bold
            font.pixelSize: 24
            color: "#FFFFFF"
        }
        Flickable {
            id: fields
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: form.implicitHeight
            implicitHeight: form.implicitHeight
            contentWidth: width
            contentHeight: form.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            ScrollBar.vertical: ScrollBar {}
            function reveal(item) {
                var y = item.mapToItem(contentItem, 0, 0).y
                if (y < contentY) contentY = Math.max(0, y - 4)
                else if (y + item.height > contentY + height)
                    contentY = Math.max(0, Math.min(contentHeight - height, y + item.height + 4 - height))
            }
            ColumnLayout {
                id: form
                width: fields.width - (fields.contentHeight > fields.height ? 8 : 0)
                spacing: 7
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: summary.implicitHeight + 22
                    radius: 8
                    color: "#10393F"
                    ColumnLayout {
                        id: summary
                        x: 14; width: parent.width - 28
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Text {
                            Layout.fillWidth: true
                            text: editor.machineName
                            textFormat: Text.PlainText
                            font.weight: Font.DemiBold
                            font.pixelSize: 18
                            color: "#FFFFFF"
                            wrapMode: Text.Wrap
                        }
                        Text { text: qsTr("Moscow time (MSK)"); font.pixelSize: 14; color: "#83EACE" }
                        Text {
                            objectName: "bookingOriginalInterval"
                            Layout.fillWidth: true
                            visible: !!editor.originalInterval
                            text: qsTr("Current booking · %1").arg(editor.originalInterval)
                            color: "#D6EAE7"; font.pixelSize: 14; wrapMode: Text.Wrap
                        }
                    }
                }
                Text { text: qsTr("Date"); color: "#BCBEC5"; font.pixelSize: 14 }
                FogHubBookingDay {
                    id: dates
                    prefix: "bookingEditor"
                    Layout.fillWidth: true
                    firstDate: controller ? controller.firstDate : ""
                    lastDate: controller ? controller.lastDate : ""
                    date: editor.day
                    enabled: editor.ready
                    above: discard
                    below: start.enabled ? start : discard
                    onSelected: function(value) {editor.chooseDay(value)}
                    onActiveFocusChanged: if (activeFocus) fields.reveal(this)
                }
                Text { text: qsTr("Start time"); color: "#BCBEC5"; font.pixelSize: 14 }
                ComboBox {
                    id: start
                    objectName: "bookingHour"
                    Layout.fillWidth: true
                    Layout.preferredHeight: 42
                    model: editor.hours.map(function(h) { return ("0" + h).slice(-2) + ":00" })
                    currentIndex: editor.hours.indexOf(editor.hour)
                    displayText: currentIndex < 0 ? qsTr("Select a start time") : currentText
                    Accessible.name: qsTr("Start time") + " · " + displayText
                    enabled: editor.ready && count > 0
                    onActivated: {
                        editor.hour = editor.hours[currentIndex]
                        if (editor.maxHours) editor.lengthHours = Math.min(editor.lengthHours, editor.maxHours)
                    }
                    onActiveFocusChanged: if (activeFocus) fields.reveal(this)
                    Keys.onUpPressed: function(event) {
                        if (popup.visible) event.accepted = false
                        else dates.control.forceActiveFocus(Qt.TabFocusReason)
                    }
                    Keys.onDownPressed: function(event) {
                        if (popup.visible) event.accepted = false
                        else duration.forceActiveFocus(Qt.TabFocusReason)
                    }
                    background: Rectangle {
                        radius: 8; color: "#282B31"; border.color: start.activeFocus ? "#83EACE" : "#50545C"
                        border.width: start.activeFocus ? 2 : 1
                    }
                }
                Text { text: qsTr("Duration"); color: "#BCBEC5"; font.pixelSize: 14 }
                SpinBox {
                    id: duration
                    objectName: "bookingLength"
                    Layout.fillWidth: true
                    Layout.preferredHeight: 42
                    enabled: editor.ready && editor.maxHours > 0
                    from: 1
                    to: Math.max(1, editor.maxHours, editor.lengthHours)
                    value: editor.lengthHours
                    textFromValue: function(value, locale) { return qsTr("%1 h").arg(value) }
                    Accessible.name: qsTr("Duration") + " · " + displayText
                    onValueModified: editor.lengthHours = value
                    onActiveFocusChanged: if (activeFocus) fields.reveal(this)
                    Keys.onLeftPressed: if (editor.lengthHours > 1) editor.lengthHours--
                    Keys.onRightPressed: if (editor.lengthHours < editor.maxHours) editor.lengthHours++
                    Keys.onUpPressed: start.forceActiveFocus(Qt.TabFocusReason)
                    Keys.onDownPressed: (submit.enabled ? submit : discard).forceActiveFocus(Qt.TabFocusReason)
                    background: Rectangle {
                        radius: 8; color: "#282B31"; border.color: duration.activeFocus ? "#83EACE" : "#50545C"
                        border.width: duration.activeFocus ? 2 : 1
                    }
                }
                Text {
                    Layout.fillWidth: true
                    text: controller ? qsTr("Late arrival allowance · %1 min").arg(controller.delay) : ""
                    color: "#D6D8DC"; font.pixelSize: 14; wrapMode: Text.Wrap
                }
                Text {
                    Layout.fillWidth: true
                    text: controller ? qsTr("Missed booking fee · %1 ₽").arg(controller.penalty) : ""
                    color: "#D6D8DC"; font.pixelSize: 14; wrapMode: Text.Wrap
                }
            }
        }
        Text {
            objectName: "bookingEditorFeedback"
            Layout.fillWidth: true
            visible: !!text
            text: editor.submitted && editor.feedback ? editor.feedback :
                  editor.ready && !editor.canSave ? qsTr("Choose an available start time and duration.") : ""
            color: "#F8BF55"
            font.pixelSize: 14
            wrapMode: Text.Wrap
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            FogHubButton {
                id: discard
                objectName: "bookingDiscard"
                Layout.fillWidth: true
                text: qsTr("Back")
                onClicked: editor.close()
                KeyNavigation.up: duration.enabled ? duration : null
                KeyNavigation.right: submit.enabled ? submit : null
            }
            FogHubButton {
                id: submit
                objectName: "bookingSave"
                Layout.fillWidth: true
                text: editor.bookingId ? qsTr("Save") : qsTr("Book")
                accent: true
                enabled: editor.canSave
                opacity: enabled ? 1 : 0.55
                onClicked: editor.save()
                KeyNavigation.left: discard
                KeyNavigation.up: duration
            }
        }
    }
}
