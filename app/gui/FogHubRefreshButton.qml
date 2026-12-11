import QtQuick 2.9
import QtQuick.Controls 2.2

FogHubButton {
    implicitWidth: 40
    implicitHeight: 40
    leadingIcon: "../res/foghub_profile_refresh.svg"
    Accessible.name: qsTr("Refresh")
    ToolTip.visible: hovered || activeFocus
    ToolTip.delay: 700
    ToolTip.text: Accessible.name
}
