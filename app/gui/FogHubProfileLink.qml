import QtQuick 2.9
import QtQuick.Layouts 1.3

FogHubButton {
    id: control
    property bool divider: true
    Layout.fillWidth: true
    Layout.preferredHeight: Math.max(50, label.implicitHeight + 20)
    background: Rectangle {
        radius: 8
        color: control.hovered ? "#33373F" : "transparent"
        border.color: "#83EACE"
        border.width: control.activeFocus ? 2 : 0
        Rectangle {
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            height: 1
            color: "#50545C"
            visible: control.divider && !control.activeFocus
        }
    }
    contentItem: RowLayout {
        spacing: 12
        Image {
            Layout.leftMargin: 12
            Layout.preferredWidth: 22
            Layout.preferredHeight: 22
            source: control.leadingIcon
        }
        Text {
            id: label
            Layout.fillWidth: true
            text: control.text
            font.pixelSize: 16
            font.weight: Font.Medium
            color: "#FFFFFF"
            wrapMode: Text.Wrap
        }
        Text {
            Layout.rightMargin: 12
            text: "›"
            font.pixelSize: 24
            color: "#BCBEC5"
            Accessible.ignored: true
        }
    }
}
