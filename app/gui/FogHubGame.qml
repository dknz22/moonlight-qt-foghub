import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3

FogHubPage {
    id: page
    property int gameId
    property string gameName
    property bool returnToComputers: false
    readonly property bool menuRefreshEnabled: !detail.busy
    function refreshFromMenu() { if (menuRefreshEnabled) detail.refresh() }
    objectName: qsTr("Game details")
    entryFocus: detail.value ? findButton : (detail.failed ? state.action : scroll)

    Keys.onPressed: function(event) {
        if (detail.value && (event.key === Qt.Key_Menu || (event.key === Qt.Key_F && event.modifiers === Qt.NoModifier))) {
            if (!event.isAutoRepeat) bookmark.clicked()
            event.accepted = true
        }
    }
    FogHubData { id: detail; kind: "game" }
    Component.onCompleted: detail.start({ id: gameId })

    Text {
        id: refreshError
        objectName: "gameRefreshError"
        visible: (detail.failed || detail.favoriteError !== 0) && !!detail.value
        anchors.top: parent.top
        anchors.topMargin: 4
        anchors.horizontalCenter: parent.horizontalCenter
        width: page.bodyWidth
        text: detail.favoriteError ? qsTr("Couldn’t update favorites. Try again.") : qsTr("Couldn’t refresh game details. Use Refresh to try again.")
        color: "#FF958D"
        wrapMode: Text.Wrap
    }

    Flickable {
        id: scroll
        objectName: "gameDetailScroll"
        anchors.top: parent.top
        anchors.topMargin: refreshError.visible ? refreshError.height + 8 : 0
        anchors.bottom: parent.bottom
        width: parent.width
        contentWidth: width
        contentHeight: content.height + page.gutter * 2
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        ScrollBar.vertical: ScrollBar {}
        function scrollBy(amount) {
            contentY = Math.max(0, Math.min(contentHeight - height, contentY + amount))
        }
        Keys.onDownPressed: scrollBy(Math.max(60, height / 3))
        Keys.onUpPressed: scrollBy(-Math.max(60, height / 3))
        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp) {
                scrollBy((event.key === Qt.Key_PageDown ? 1 : -1) * height * 0.9)
                event.accepted = true
            }
        }
        Keys.onReturnPressed: { if (findButton.visible) findButton.clicked() }
        Keys.onEnterPressed: { if (findButton.visible) findButton.clicked() }

        GridLayout {
            id: content
            visible: !!detail.value
            y: page.gutter
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(1200, page.bodyWidth)
            columns: width < 720 ? 1 : 2
            columnSpacing: 32
            rowSpacing: 20
            FogHubArt {
                Layout.fillWidth: content.columns === 1
                Layout.preferredWidth: content.columns === 1 ? 1 : content.width * 0.47
                Layout.preferredHeight: Math.round(width * 9 / 16)
                Layout.alignment: Qt.AlignTop
                artworkUrl: detail.value ? detail.value.image : ""
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: 16
                Text {
                    objectName: "gameDetailTitle"
                    Layout.fillWidth: true
                    text: detail.value ? detail.value.name : page.gameName
                    textFormat: Text.PlainText
                    color: "#FFFFFF"
                    font.pixelSize: page.width < 640 ? 28 : 36
                    font.weight: Font.Bold
                    wrapMode: Text.Wrap
                }
                Flow {
                    Layout.fillWidth: true
                    visible: tags.count > 0
                    spacing: 6
                    Repeater {
                        id: tags
                        model: detail.value && detail.value.tags ? detail.value.tags : []
                        Rectangle {
                            width: Math.min(genre.implicitWidth + 18, content.width)
                            height: 26
                            color: "#282B31"
                            radius: 6
                            Text {
                                id: genre
                                anchors.fill: parent
                                anchors.leftMargin: 9
                                anchors.rightMargin: 9
                                text: modelData
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                verticalAlignment: Text.AlignVCenter
                                font.pixelSize: 13
                                color: "#D6D8DC"
                            }
                        }
                    }
                }
                Row {
                    visible: detail.value && detail.value.count !== null && detail.value.count !== undefined
                    spacing: 8
                    Image {
                        width: 20; height: 20
                        source: "../res/desktop_windows-48px.svg"
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: parent.visible ? qsTr("Available PCs · %1").arg(detail.value.count) : ""
                        font.pixelSize: 15
                        color: "#83EACE"
                    }
                }
                GridLayout {
                    id: actions
                    Layout.fillWidth: true
                    columns: width < Math.max(200, findButton.implicitWidth) + bookmark.implicitWidth + 12 ? 1 : 2
                    columnSpacing: 12
                    rowSpacing: 10
                    FogHubButton {
                        id: findButton
                        Layout.fillWidth: actions.columns === 1
                        Layout.preferredWidth: Math.max(200, implicitWidth)
                        Layout.preferredHeight: 46
                        visible: !!detail.value
                        text: qsTr("Find computers")
                        accent: true
                        onClicked: {
                            if (page.returnToComputers) { stackView.pop(); return }
                            stackView.push("qrc:/gui/FogHubComputers.qml", {
                                gameId: page.gameId, gameName: detail.value.name, gameImage: detail.value.image,
                                gameGenre: detail.value.genre
                            })
                        }
                        KeyNavigation.right: bookmark
                        Keys.onDownPressed: scroll.scrollBy(scroll.height / 3)
                        Keys.onUpPressed: scroll.scrollBy(-scroll.height / 3)
                    }
                    FogHubGameBookmark {
                        id: bookmark
                        sourceData: detail
                        game: detail.value
                        Layout.fillWidth: actions.columns === 1
                        KeyNavigation.left: findButton
                        Keys.onUpPressed: scroll.scrollBy(-scroll.height / 3)
                    }
                }
                Text {
                    Layout.topMargin: 4
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: detail.value ? detail.value.description || "" : ""
                    textFormat: Text.PlainText
                    color: "#D6D8DC"
                    font.pixelSize: 16
                    lineHeight: 1.25
                    wrapMode: Text.Wrap
                }
            }
        }
    }

    FogHubState {
        id: state
        anchors.centerIn: parent
        width: page.bodyWidth
        visible: !detail.value && (detail.busy || detail.failed)
        busy: detail.busy
        failed: detail.failed
        onRequested: detail.fetch()
    }
}
