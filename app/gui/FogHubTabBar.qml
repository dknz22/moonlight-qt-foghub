import QtQuick 2.9
import QtQuick.Controls 2.2

Row {
    id: bar
    property int currentTab: -1
    readonly property Item computersButton: tabs.count === 3 ? tabs.itemAt(2) : null
    readonly property Item homeButton: tabs.count > 0 ? tabs.itemAt(0) : null
    property Item accountButton
    property bool compact: false
    property bool iconsOnly: false
    readonly property Item currentButton: currentTab === 2 ? accountButton :
                                          tabs.count > currentTab + 1 ? tabs.itemAt(currentTab + 1) : null
    signal tabRequested(int tab)
    spacing: compact ? 4 : 10

    Repeater {
        id: tabs
        model: [qsTr("Home"), qsTr("Games"), qsTr("Computers")]
        FogHubButton {
            id: tab
            readonly property int section: index - 1
            readonly property bool selected: bar.currentTab === section
            objectName: index === 0 ? "homeTab" : "fogHubTab" + section
            text: modelData
            Accessible.role: Accessible.PageTab
            Accessible.selected: selected
            width: bar.iconsOnly ? 40 : caption.implicitWidth + (bar.compact ? 20 : 56)
            height: 40
            contentItem: Item {
                Row {
                    anchors.centerIn: parent
                    spacing: 8
                    Image {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !bar.compact || bar.iconsOnly
                        width: 22; height: 22
                        source: ["../res/foghub_nav_home.svg", "../res/foghub_nav_games.svg",
                                 "../res/foghub_nav_computers.svg"][index]
                    }
                    Text {
                        id: caption
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !bar.iconsOnly
                        text: tab.text
                        color: tab.selected ? "#83EACE" : "#F0F2F5"
                        font.pixelSize: bar.compact ? 15 : 16
                        font.weight: Font.DemiBold
                    }
                }
            }
            background: Rectangle {
                radius: 7
                color: tab.selected ? "#193B3E" : tab.hovered ? "#33373F" : "transparent"
                border.width: tab.activeFocus ? 2 : 0
                border.color: "#83EACE"
                Rectangle {
                    visible: tab.selected
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: parent.height + 5
                    width: parent.width - 22; height: 3; radius: 1
                    color: "#83EACE"
                }
            }
            ToolTip.visible: bar.iconsOnly && (hovered || activeFocus)
            ToolTip.text: text
            ToolTip.delay: 500
            Keys.onLeftPressed: if (index > 0) tabs.itemAt(index - 1).forceActiveFocus(Qt.TabFocusReason)
            Keys.onRightPressed: (index < 2 ? tabs.itemAt(index + 1) : bar.accountButton).forceActiveFocus(Qt.TabFocusReason)
            onClicked: bar.tabRequested(section)
        }
    }
}
