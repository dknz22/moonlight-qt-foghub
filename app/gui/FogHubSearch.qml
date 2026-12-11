import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3

TextInput {
    id: field
    property string placeholderText
    signal moveDown()
    Layout.preferredHeight: 44
    leftPadding: 44
    rightPadding: clearButton.visible ? 44 : 14
    activeFocusOnTab: true
    verticalAlignment: Text.AlignVCenter
    color: "#FFFFFF"
    selectionColor: "#367564"
    selectedTextColor: "#FFFFFF"
    font.pixelSize: 16
    selectByMouse: true
    Accessible.name: placeholderText
    Accessible.role: Accessible.EditableText
    Text {
        anchors.fill: parent
        anchors.leftMargin: field.leftPadding
        anchors.rightMargin: field.rightPadding
        visible: field.text.length === 0 && !field.preeditText.length
        text: field.placeholderText
        color: "#BCBEC5"
        font: field.font
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
    }
    Rectangle {
        anchors.fill: parent
        z: -1
        radius: 9
        color: "#282B31"
        border.width: field.activeFocus ? 2 : 1
        border.color: field.activeFocus ? "#83EACE" : "#50545C"
        Item {
            x: 15
            anchors.verticalCenter: parent.verticalCenter
            width: 18
            height: 18
            Rectangle {
                width: 13; height: 13; radius: 7
                color: "transparent"
                border.width: 2
                border.color: "#BCBEC5"
            }
            Rectangle {
                x: 10; y: 12; width: 8; height: 2; radius: 1
                rotation: 45
                color: "#BCBEC5"
            }
        }
    }
    AbstractButton {
        id: clearButton
        visible: field.text.length > 0
        anchors.right: parent.right
        width: 40; height: parent.height
        hoverEnabled: true
        Accessible.name: qsTr("Clear search")
        contentItem: Text {
            text: "×"
            color: clearButton.hovered || clearButton.activeFocus ? "#83EACE" : "#BCBEC5"
            font.pixelSize: 23
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        background: Rectangle {
            color: "transparent"
            radius: 8
            border.width: clearButton.activeFocus ? 2 : 0
            border.color: "#83EACE"
        }
        onClicked: {
            field.clear()
            field.forceActiveFocus()
        }
        Keys.onReturnPressed: clicked()
        Keys.onEnterPressed: clicked()
        Keys.onDownPressed: field.moveDown()
    }
    Keys.onDownPressed: moveDown()
}
