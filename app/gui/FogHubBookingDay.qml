import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Layouts 1.3

RowLayout {
    id: field
    property string prefix: "booking"
    property string firstDate
    property string lastDate
    property string date
    property Item above
    property Item below
    readonly property alias control: choose
    readonly property int count: Math.max(0, Math.round((stamp(lastDate) - stamp(firstDate)) / 86400000) + 1) || 0
    readonly property int dayIndex: Math.round((stamp(date) - stamp(firstDate)) / 86400000)
    signal selected(string value)
    spacing: 8

    function stamp(iso) { return iso ? Date.parse(iso + "T12:00:00Z") : NaN }
    function isoAt(index) {
        return index >= 0 && index < count ? new Date(stamp(firstDate) + index * 86400000).toISOString().slice(0, 10) : ""
    }
    function label(iso) {
        if (!iso) return ""
        var parts = iso.split("-")
        return new Date(+parts[0], +parts[1] - 1, +parts[2], 12).toLocaleDateString(Qt.locale(), Locale.LongFormat)
    }
    FogHubButton {
        id: previous
        objectName: field.prefix + "PrevDay"
        Layout.preferredWidth: 40
        text: "‹"
        Accessible.name: qsTr("Previous day")
        enabled: field.dayIndex > 0
        opacity: enabled ? 1 : 0.4
        onClicked: if (enabled) field.selected(field.isoAt(field.dayIndex - 1))
        KeyNavigation.up: field.above
        KeyNavigation.down: field.below
        KeyNavigation.right: choose
    }
    FogHubButton {
        id: choose
        objectName: field.prefix + "Day"
        Layout.fillWidth: true
        text: field.label(field.date)
        Accessible.name: qsTr("Date") + " · " + text
        enabled: field.count > 0
        onClicked: picker.open()
        KeyNavigation.left: previous.enabled ? previous : null
        KeyNavigation.right: next.enabled ? next : null
        KeyNavigation.up: field.above
        KeyNavigation.down: field.below
    }
    FogHubButton {
        id: next
        objectName: field.prefix + "NextDay"
        Layout.preferredWidth: 40
        text: "›"
        Accessible.name: qsTr("Next day")
        enabled: field.dayIndex + 1 < field.count
        opacity: enabled ? 1 : 0.4
        onClicked: if (enabled) field.selected(field.isoAt(field.dayIndex + 1))
        KeyNavigation.left: choose
        KeyNavigation.up: field.above
        KeyNavigation.down: field.below
    }
    Popup {
        id: picker
        objectName: field.prefix + "DayPicker"
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(380, parent ? Math.max(1, parent.width - 24) : 380)
        height: Math.min(410, parent ? Math.max(1, parent.height - 24) : 410, 108 + 42 * Math.min(field.count, 10))
        modal: true
        focus: true
        padding: 14
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        Overlay.modal: Rectangle { color: "#99000000" }
        background: Rectangle { radius: 12; color: "#282B31"; border.color: "#50545C" }
        onOpened: {
            days.currentIndex = Math.max(0, Math.min(field.count - 1, field.dayIndex))
            days.positionViewAtIndex(days.currentIndex, ListView.Contain)
            days.forceActiveFocus(Qt.TabFocusReason)
        }
        onClosed: if (choose.enabled && choose.visible) choose.forceActiveFocus(Qt.TabFocusReason)
        contentItem: ColumnLayout {
            spacing: 8
            Text { text: qsTr("Choose a date"); font.pixelSize: 20; font.weight: Font.Bold; color: "#FFFFFF" }
            ListView {
                id: days
                objectName: field.prefix + "DateList"
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                model: field.count
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}
                function pick(index) {
                    if (index >= 0 && index < count) {
                        field.selected(field.isoAt(index))
                        picker.close()
                    }
                }
                Keys.onReturnPressed: pick(currentIndex)
                Keys.onEnterPressed: pick(currentIndex)
                delegate: FogHubButton {
                    width: days.width - 8
                    height: 40
                    text: field.label(field.isoAt(index))
                    accent: days.activeFocus && days.currentIndex === index
                    marked: field.date === field.isoAt(index)
                    focusPolicy: Qt.NoFocus
                    onClicked: days.pick(index)
                }
            }
            FogHubButton {
                Layout.fillWidth: true
                text: qsTr("Cancel")
                onClicked: picker.close()
                KeyNavigation.up: days
            }
        }
    }
}
