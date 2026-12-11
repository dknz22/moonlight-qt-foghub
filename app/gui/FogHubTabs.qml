import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3

FogHubPage {
    id: shell
    objectName: "FogHub"
    property int currentTab: 0
    readonly property Item currentPage: currentTab === 0 ? games.item
                                      : currentTab === 1 ? computers.item : profile.item
    entryFocus: currentPage ? currentPage.entryFocus : tabs.currentButton

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        FogHubTabBar {
            id: tabs
            Layout.fillWidth: true
            currentTab: shell.currentTab
            gutter: shell.gutter
            contentFocus: shell.currentPage ? shell.currentPage.entryFocus : null
            onTabRequested: function(index) { shell.currentTab = index }
            onBackRequested: shell.StackView.view.pop()
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Keys.onUpPressed: tabs.currentButton.forceActiveFocus(Qt.TabFocusReason)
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
