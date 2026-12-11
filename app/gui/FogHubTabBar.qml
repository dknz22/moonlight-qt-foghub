import QtQuick 2.9
import QtQuick.Controls 2.2

Rectangle {
    id: bar
    property int currentTab
    property int gutter
    property Item contentFocus
    readonly property Item currentButton: tabs.count > currentTab ? tabs.itemAt(currentTab) : null
    signal tabRequested(int index)
    signal backRequested()

    implicitHeight: 52
    color: "#1B1D22"

    Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width; height: 1
        color: "#34383F"
    }

    Row {
        anchors.left: parent.left
        anchors.leftMargin: bar.gutter
        height: parent.height

        FogHubButton {
            id: back
            objectName: "fogHubNavBack"
            anchors.verticalCenter: parent.verticalCenter
            width: 40; height: 40
            leadingIcon: "../res/arrow_left.svg"
            Accessible.name: qsTr("Back")
            onClicked: bar.backRequested()
            Keys.onRightPressed: tabs.itemAt(0).clicked()
            Keys.onDownPressed: if (bar.contentFocus) bar.contentFocus.forceActiveFocus(Qt.TabFocusReason)
            background: Rectangle {
                radius: 8
                color: back.hovered ? "#282B31" : "transparent"
                border.width: back.activeFocus ? 2 : 0
                border.color: "#83EACE"
            }
        }

        Repeater {
            id: tabs
            model: [qsTr("Games"), qsTr("Computers"), qsTr("Profile")]
            AbstractButton {
                id: tab
                objectName: "fogHubTab" + index
                width: Math.max(0, Math.min(148, (bar.width - 2 * bar.gutter - back.width) / tabs.count))
                height: bar.height
                text: modelData
                hoverEnabled: true
                activeFocusOnTab: true
                Accessible.role: Accessible.PageTab
                Accessible.name: text
                Accessible.selected: bar.currentTab === index
                onClicked: {
                    bar.tabRequested(index)
                    if (visible) forceActiveFocus(Qt.TabFocusReason)
                }
                Keys.onReturnPressed: clicked()
                Keys.onEnterPressed: clicked()
                Keys.onLeftPressed: {
                    if (index > 0) tabs.itemAt(index - 1).clicked()
                    else back.forceActiveFocus(Qt.TabFocusReason)
                }
                Keys.onRightPressed: if (index + 1 < tabs.count) tabs.itemAt(index + 1).clicked()
                Keys.onDownPressed: if (bar.contentFocus) bar.contentFocus.forceActiveFocus(Qt.TabFocusReason)

                contentItem: Text {
                    text: tab.text
                    color: index === bar.currentTab ? "#83EACE" : "#BCBEC5"
                    font.pixelSize: 16
                    font.weight: Font.DemiBold
                    minimumPixelSize: 12
                    fontSizeMode: Text.HorizontalFit
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle {
                    color: tab.hovered ? "#282B31" : "transparent"
                    border.width: tab.activeFocus ? 1 : 0
                    border.color: "#83EACE"
                    Rectangle {
                        visible: index === bar.currentTab
                        anchors.bottom: parent.bottom
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width * 0.7; height: 3
                        color: "#83EACE"
                    }
                }
            }
        }
    }
}
