import QtQuick 2.9
import QtQuick.Layouts 1.3

ColumnLayout {
    id: control
    property string label
    property string errorText
    property Item previousField
    property Item nextField
    property alias field: editor
    property alias text: editor.text
    property alias echoMode: editor.echoMode
    property alias inputMethodHints: editor.inputMethodHints
    property alias readOnly: editor.readOnly
    signal accepted()
    signal edited()
    signal focused()
    spacing: 6

    Text {
        Layout.fillWidth: true
        text: control.label
        color: "#BCBEC5"
        font.pixelSize: 14
        wrapMode: Text.Wrap
    }
    Rectangle {
        Layout.fillWidth: true
        Layout.preferredHeight: 46
        radius: 8
        color: "#282B31"
        border.width: editor.activeFocus ? 2 : 1
        border.color: control.errorText ? "#FF958D" : editor.activeFocus ? "#83EACE" : "#50545C"
        TextInput {
            id: editor
            anchors.fill: parent
            leftPadding: 13
            rightPadding: 13
            verticalAlignment: Text.AlignVCenter
            clip: true
            activeFocusOnTab: true
            selectByMouse: true
            passwordMaskDelay: 0
            color: "#FFFFFF"
            selectionColor: "#367564"
            selectedTextColor: "#FFFFFF"
            font.pixelSize: 16
            Accessible.name: control.label
            Accessible.passwordEdit: echoMode === TextInput.Password
            Accessible.description: control.errorText
            KeyNavigation.priority: KeyNavigation.BeforeItem
            KeyNavigation.up: control.previousField
            KeyNavigation.down: control.nextField
            onActiveFocusChanged: if (activeFocus) control.focused()
            onAccepted: control.accepted()
            onTextEdited: control.edited()
        }
    }
    Text {
        Layout.fillWidth: true
        visible: text.length > 0
        text: control.errorText
        color: "#FF958D"
        font.pixelSize: 14
        wrapMode: Text.Wrap
    }
}
