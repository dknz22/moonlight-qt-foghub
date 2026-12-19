import QtQuick 2.9
import QtQuick.Controls 2.2

FogHubPage {
    id: shell
    objectName: "FogHub"
    property int currentTab: 0
    readonly property Item currentPage: currentTab === 0 ? games.item
                                      : currentTab === 1 ? computers.item : profile.item
    entryFocus: currentPage ? currentPage.entryFocus : null
    signal toolbarRequested()
    Keys.onUpPressed: toolbarRequested()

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
