import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Layouts 1.3

ColumnLayout {
    id: control
    property string label
    property bool fractional: false
    property var suggestions: []
    property alias text: input.text
    property alias input: input
    property string errorText
    property Item previousField
    property Item nextField
    signal focused()
    spacing: 5

    Text {
        Layout.fillWidth: true
        text: control.label
        color: "#BCBEC5"
        font.pixelSize: 14
        wrapMode: Text.Wrap
    }

    Rectangle {
        id: field
        Layout.fillWidth: true
        Layout.preferredHeight: 44
        radius: 8
        color: "#282B31"
        border.width: input.activeFocus || arrow.activeFocus ? 2 : 1
        border.color: control.errorText ? "#FF958D" : (border.width === 2 ? "#83EACE" : "#50545C")
        TextInput {
            id: input
            anchors.left: parent.left
            anchors.right: arrow.left
            anchors.leftMargin: 13
            anchors.verticalCenter: parent.verticalCenter
            height: parent.height
            verticalAlignment: Text.AlignVCenter
            clip: true
            color: "#FFFFFF"
            font.pixelSize: 16
            maximumLength: 24
            selectByMouse: true
            activeFocusOnTab: true
            inputMethodHints: control.fractional ? Qt.ImhFormattedNumbersOnly : Qt.ImhDigitsOnly
            Accessible.name: control.label
            Accessible.description: control.errorText
            selectionColor: "#367564"
            selectedTextColor: "#FFFFFF"
            onTextChanged: control.errorText = ""
            onActiveFocusChanged: if (activeFocus) control.focused()
            Keys.onReturnPressed: menu.open()
            Keys.onEnterPressed: menu.open()
            KeyNavigation.up: control.previousField
            KeyNavigation.down: control.nextField
            Keys.onRightPressed: function(event) {
                if (cursorPosition === length) arrow.forceActiveFocus(Qt.TabFocusReason)
                else event.accepted = false
            }
            Text {
                anchors.fill: parent
                visible: input.text.length === 0 && !input.preeditText.length
                text: qsTr("Any")
                verticalAlignment: Text.AlignVCenter
                font: input.font
                color: "#BCBEC5"
            }
        }
        AbstractButton {
            id: arrow
            anchors.right: parent.right
            width: 44; height: parent.height
            hoverEnabled: true
            activeFocusOnTab: true
            Accessible.name: qsTr("Suggested values · %1").arg(control.label)
            contentItem: Text {
                text: "▾"
                font.pixelSize: 18
                color: arrow.activeFocus || arrow.hovered ? "#83EACE" : "#BCBEC5"
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
            }
            background: Rectangle {
                color: arrow.hovered ? "#383D44" : "transparent"
                radius: 8
                border.width: arrow.activeFocus ? 2 : 0
                border.color: "#83EACE"
            }
            onActiveFocusChanged: if (activeFocus) control.focused()
            onClicked: menu.open()
            Keys.onReturnPressed: menu.open()
            Keys.onEnterPressed: menu.open()
            KeyNavigation.left: input
            KeyNavigation.up: control.previousField
            KeyNavigation.down: control.nextField
        }
        Menu {
            id: menu
            y: field.height
            width: field.width
            margins: 8
            Instantiator {
                model: control.suggestions
                delegate: MenuItem {
                    text: String(modelData).replace(".", Qt.locale().decimalPoint)
                    onTriggered: {
                        input.text = text
                        input.forceActiveFocus(Qt.TabFocusReason)
                    }
                }
                onObjectAdded: function(index, object) { menu.insertItem(index, object) }
                onObjectRemoved: function(index, object) { menu.removeItem(object) }
            }
        }
    }
    Text {
        Layout.fillWidth: true
        visible: !!control.errorText
        text: control.errorText
        color: "#FF958D"
        font.pixelSize: 13
        wrapMode: Text.Wrap
    }
}
