import QtQuick 2.9
import QtQuick.Controls 2.2

AbstractButton {
    id: control
    property bool accent: false
    property bool marked: false
    property url leadingIcon
    implicitWidth: contentItem.implicitWidth + 32
    implicitHeight: 40
    hoverEnabled: true
    activeFocusOnTab: true
    Accessible.name: text
    contentItem: Item {
        implicitWidth: label.implicitWidth + (icon.visible ? 26 : 0)
        Row {
            anchors.centerIn: parent
            width: Math.min(parent.width, parent.implicitWidth)
            spacing: 6
            Image {
                id: icon
                visible: source.toString().length > 0
                source: control.leadingIcon
                width: 20; height: 20
                anchors.verticalCenter: parent.verticalCenter
            }
            Text {
                id: label
                visible: control.text.length > 0
                width: Math.max(0, parent.width - (icon.visible ? 26 : 0))
                text: control.text
                color: control.accent ? "#152724" : control.marked ? "#83EACE" : "#FFFFFF"
                font.pixelSize: 14
                font.weight: Font.DemiBold
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
            }
        }
    }
    background: Rectangle {
        radius: 8
        color: control.accent ? (control.hovered ? "#A0F4DD" : "#83EACE")
                              : (control.hovered ? "#393D45" : "#282B31")
        border.width: control.activeFocus ? 2 : control.marked ? 1 : 0
        border.color: control.accent ? "#FFFFFF" : "#83EACE"
    }
    Keys.onReturnPressed: clicked()
    Keys.onEnterPressed: clicked()
}
