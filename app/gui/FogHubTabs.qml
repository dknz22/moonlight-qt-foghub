import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3

FogHubPage {
    id: shell
    objectName: "FogHub"
    property int currentTab: 0
    readonly property Item currentPage: currentTab === 0 ? games.item
                                      : currentTab === 1 ? computers.item : profile.item
    entryFocus: currentPage ? currentPage.entryFocus : tabs.itemAt(currentTab)

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 46
            color: "#1B1D22"
            Rectangle {
                anchors.bottom: parent.bottom
                width: parent.width; height: 1
                color: "#34383F"
            }
            Row {
                anchors.left: parent.left
                anchors.leftMargin: shell.gutter
                height: parent.height
                Repeater {
                    id: tabs
                    model: [qsTr("Games"), qsTr("Computers"), qsTr("Profile")]
                    AbstractButton {
                        id: tab
                        objectName: "fogHubTab" + index
                        width: Math.min(170, shell.bodyWidth / tabs.count)
                        height: parent.height
                        text: modelData
                        hoverEnabled: true
                        activeFocusOnTab: true
                        Accessible.role: Accessible.PageTab
                        Accessible.name: text
                        Accessible.selected: shell.currentTab === index
                        onClicked: {
                            shell.currentTab = index
                            forceActiveFocus(Qt.TabFocusReason)
                        }
                        Keys.onReturnPressed: clicked()
                        Keys.onEnterPressed: clicked()
                        Keys.onLeftPressed: {
                            if (index > 0) tabs.itemAt(index - 1).clicked()
                        }
                        Keys.onRightPressed: {
                            if (index + 1 < tabs.count) tabs.itemAt(index + 1).clicked()
                        }
                        Keys.onDownPressed: {
                            if (shell.currentPage && shell.currentPage.entryFocus)
                                shell.currentPage.entryFocus.forceActiveFocus(Qt.TabFocusReason)
                        }
                        contentItem: Text {
                            text: tab.text
                            color: index === shell.currentTab ? "#83EACE" : "#BCBEC5"
                            font.pixelSize: 16
                            font.weight: Font.DemiBold
                            minimumPixelSize: 13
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
                                visible: index === shell.currentTab
                                anchors.bottom: parent.bottom
                                width: parent.width; height: 3
                                color: "#83EACE"
                            }
                        }
                    }
                }
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Keys.onUpPressed: tabs.itemAt(shell.currentTab).forceActiveFocus(Qt.TabFocusReason)
            Loader {
                id: games
                property bool visited: false
                anchors.fill: parent
                visible: shell.currentTab === 0
                active: visible || visited
                onLoaded: visited = true
                source: "FogHubGames.qml"
            }
            Loader {
                id: computers
                property bool visited: false
                anchors.fill: parent
                visible: shell.currentTab === 1
                active: visible || visited
                onLoaded: visited = true
                source: "FogHubComputers.qml"
            }
            Loader {
                id: profile
                property bool visited: false
                anchors.fill: parent
                visible: shell.currentTab === 2
                active: visible || visited
                onLoaded: visited = true
                source: "FogHubProfile.qml"
            }
        }
    }
}
