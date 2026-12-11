import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Controls.Material 2.2
import QtQuick.Layouts 1.3

Popup {
    id: dialog
    property var choices: []
    property Item opener
    signal applied(int kind, string date)
    parent: Overlay.overlay
    anchors.centerIn: parent
    modal: true
    focus: true
    padding: width < 380 ? 14 : 20
    width: Math.min(440, parent ? Math.max(1, parent.width - 24) : 440)
    height: Math.min(parent ? Math.max(1, parent.height - 24) : 370, form.implicitHeight + 2 * padding)
    Overlay.modal: Rectangle { color: "#99000000" }
    Material.theme: Material.Dark
    Material.accent: "#83EACE"
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    background: Rectangle { radius: 12; color: "#1B1D22"; border.color: "#50545C" }
    onOpened: typeField.control.forceActiveFocus(Qt.TabFocusReason)
    onClosed: if (opener && opener.visible) opener.forceActiveFocus(Qt.TabFocusReason)

    function edit(kind, date, button) {
        opener = button
        typeField.selectedId = kind
        day.text = date
        day.errorText = ""
        fields.contentY = 0
        open()
    }

    function submit() {
        if (day.text && !day.parsed()) {
            day.errorText = qsTr("Enter a valid date in YYYY-MM-DD format.")
            day.control.forceActiveFocus(Qt.TabFocusReason)
            fields.reveal(day)
            return
        }
        close()
        applied(typeField.selectedId, day.text)
    }

    contentItem: ColumnLayout {
        id: form
        spacing: 14
        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: qsTr("Transaction filters")
                font.pixelSize: 22
                font.weight: Font.Bold
                color: "#FFFFFF"
                wrapMode: Text.Wrap
            }
            FogHubButton {
                text: "×"
                implicitWidth: 38
                Accessible.name: qsTr("Cancel")
                onClicked: dialog.close()
                KeyNavigation.down: typeField.control
            }
        }
        Flickable {
            id: fields
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: body.implicitHeight
            implicitHeight: body.implicitHeight
            contentWidth: width
            contentHeight: body.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}
            function reveal(item) {
                var y = item.mapToItem(body, 0, 0).y
                if (y < contentY) contentY = y
                else if (y + item.height > contentY + height)
                    contentY = Math.max(0, Math.min(contentHeight - height, y + item.height - height))
            }
            ColumnLayout {
                id: body
                width: fields.width - (fields.contentHeight > fields.height ? 10 : 0)
                spacing: 14
                FogHubHistoryChoice {
                    id: typeField
                    Layout.fillWidth: true
                    label: qsTr("Transaction type")
                    choices: dialog.choices
                    onFocused: fields.reveal(this)
                    KeyNavigation.right: day.control
                }
                FogHubHistoryDate {
                    id: day
                    Layout.fillWidth: true
                    label: qsTr("Transaction date")
                    onFocused: fields.reveal(this)
                    KeyNavigation.up: typeField.control
                    KeyNavigation.down: apply
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            FogHubButton {
                id: reset
                Layout.fillWidth: true
                text: qsTr("Reset")
                onClicked: { typeField.selectedId = 0; day.text = ""; day.errorText = "" }
                KeyNavigation.up: day.control
                KeyNavigation.right: apply
            }
            FogHubButton {
                id: apply
                Layout.fillWidth: true
                accent: true
                text: qsTr("Apply")
                onClicked: dialog.submit()
                KeyNavigation.up: day.control
                KeyNavigation.left: reset
            }
        }
    }
}
