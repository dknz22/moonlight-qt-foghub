import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Layouts 1.3

ColumnLayout {
    id: field
    property string label
    property string errorText
    property alias text: editor.text
    property alias control: editor
    property alias calendarButton: choose
    signal focused()
    spacing: 4

    function makeDate(year, month, day) {
        var date = new Date(2000, 0, 1, 12)
        date.setFullYear(year, month, day)
        return date
    }

    function parsed() {
        var match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(editor.text)
        if (!match || Number(match[1]) < 1) return null
        var year = Number(match[1]), month = Number(match[2]) - 1, day = Number(match[3])
        var date = makeDate(year, month, day)
        return date.getFullYear() === year && date.getMonth() === month && date.getDate() === day ? date : null
    }

    Text {
        Layout.fillWidth: true
        text: field.label
        color: "#BCBEC5"
        font.pixelSize: 14
        wrapMode: Text.Wrap
    }
    RowLayout {
        Layout.fillWidth: true
        spacing: 6
        TextField {
            id: editor
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            Layout.preferredHeight: 44
            leftPadding: 12
            rightPadding: 8
            color: "#FFFFFF"
            font.pixelSize: 16
            selectByMouse: true
            maximumLength: 10
            Accessible.name: field.label
            Accessible.description: field.errorText || hint.text
            onTextChanged: field.errorText = ""
            onActiveFocusChanged: if (activeFocus) field.focused()
            onAccepted: nextItemInFocusChain().forceActiveFocus(Qt.TabFocusReason)
            background: Rectangle {
                radius: 8
                color: "#282B31"
                border.width: editor.activeFocus ? 2 : 1
                border.color: field.errorText ? "#FF958D" : editor.activeFocus ? "#83EACE" : "#50545C"
            }
            Text {
                id: hint
                anchors.fill: parent
                anchors.leftMargin: editor.leftPadding
                anchors.rightMargin: editor.rightPadding
                visible: !editor.text.length
                text: qsTr("YYYY-MM-DD")
                color: "#BCBEC5"
                font: editor.font
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
            }
        }
        FogHubButton {
            id: choose
            text: qsTr("Calendar")
            Accessible.name: field.label + " · " + text
            Layout.preferredHeight: 44
            onActiveFocusChanged: if (activeFocus) field.focused()
            onClicked: {
                picker.cursor = field.parsed() || new Date()
                picker.open()
            }
        }
    }
    Text {
        Layout.fillWidth: true
        visible: text.length > 0
        text: field.errorText
        color: "#FF958D"
        font.pixelSize: 14
        wrapMode: Text.Wrap
    }

    Popup {
        id: picker
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(336, parent ? parent.width - 12 : 336)
        height: Math.min(330, parent ? parent.height - 12 : 330)
        modal: true
        focus: true
        padding: 10
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        Overlay.modal: Rectangle { color: "#99000000" }
        background: Rectangle { radius: 10; color: "#282B31"; border.color: "#50545C" }
        property date cursor: new Date()
        readonly property int firstWeekday: Qt.locale().firstDayOfWeek % 7
        readonly property int offset: (field.makeDate(cursor.getFullYear(), cursor.getMonth(), 1).getDay() - firstWeekday + 7) % 7
        readonly property int length: field.makeDate(cursor.getFullYear(), cursor.getMonth() + 1, 0).getDate()
        onOpened: grid.forceActiveFocus(Qt.TabFocusReason)
        onClosed: choose.forceActiveFocus(Qt.TabFocusReason)

        function moveMonths(delta) {
            var last = field.makeDate(cursor.getFullYear(), cursor.getMonth() + delta + 1, 0)
            moveTo(field.makeDate(last.getFullYear(), last.getMonth(), Math.min(cursor.getDate(), last.getDate())))
        }
        function moveTo(date) {
            if (date.getFullYear() >= 1 && date.getFullYear() <= 9999) cursor = date
        }
        function selectDay(day) {
            var iso = Qt.formatDate(field.makeDate(cursor.getFullYear(), cursor.getMonth(), day), "yyyy-MM-dd")
            editor.text = iso
            picker.close()
        }

        contentItem: ColumnLayout {
            spacing: 4
            RowLayout {
                Layout.fillWidth: true
                FogHubButton {
                    text: "‹"
                    Accessible.name: qsTr("Previous month")
                    onClicked: picker.moveMonths(-1)
                }
                Text {
                    Layout.fillWidth: true
                    text: Qt.locale().standaloneMonthName(picker.cursor.getMonth(), Locale.LongFormat) +
                          " " + picker.cursor.getFullYear()
                    horizontalAlignment: Text.AlignHCenter
                    font.pixelSize: 16
                    color: "#FFFFFF"
                }
                FogHubButton {
                    text: "›"
                    Accessible.name: qsTr("Next month")
                    onClicked: picker.moveMonths(1)
                }
            }
            Row {
                Layout.fillWidth: true
                Repeater {
                    model: 7
                    Text {
                        width: parent.width / 7
                        color: "#BCBEC5"
                        horizontalAlignment: Text.AlignHCenter
                        text: Qt.locale().dayName((picker.firstWeekday + index) % 7, Locale.ShortFormat)
                    }
                }
            }
            Grid {
                id: grid
                Layout.fillWidth: true
                Layout.fillHeight: true
                columns: 7
                activeFocusOnTab: true
                Accessible.name: picker.cursor.toLocaleDateString(Qt.locale(), Locale.LongFormat)
                Keys.onPressed: function(event) {
                    var delta = 0
                    switch (event.key) {
                    case Qt.Key_Left: delta = -1; break
                    case Qt.Key_Right: delta = 1; break
                    case Qt.Key_Up: delta = -7; break
                    case Qt.Key_Down: delta = 7; break
                    case Qt.Key_PageUp: picker.moveMonths(-1); break
                    case Qt.Key_PageDown: picker.moveMonths(1); break
                    case Qt.Key_Space:
                    case Qt.Key_Return:
                    case Qt.Key_Enter: picker.selectDay(picker.cursor.getDate()); break
                    default: return
                    }
                    if (delta) picker.moveTo(field.makeDate(picker.cursor.getFullYear(), picker.cursor.getMonth(), picker.cursor.getDate() + delta))
                    event.accepted = true
                }
                Repeater {
                    model: 42
                    Item {
                        width: grid.width / 7
                        height: grid.height / 6
                        readonly property int day: index + 1 - picker.offset
                        FogHubButton {
                            anchors.fill: parent
                            anchors.margins: 1
                            visible: parent.day >= 1 && parent.day <= picker.length
                            focusPolicy: Qt.NoFocus
                            text: String(parent.day)
                            accent: parent.day === picker.cursor.getDate()
                            onClicked: picker.selectDay(parent.day)
                        }
                    }
                }
            }
        }
    }
}
