import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3
import "FogHubApi.js" as Api

FogHubPage {
    id: page
    objectName: qsTr("FogHub")
    entryFocus: search
    property int mode: 0
    readonly property var modeIds: [0, 12, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
    readonly property int modeIndex: modeIds.indexOf(mode)
    readonly property bool needsLogin: mode === 12 && !catalog.signedIn
    Keys.onPressed: function(event) {
        if (grid.activeFocus && grid.currentItem && (event.key === Qt.Key_Menu ||
                (event.key === Qt.Key_F && event.modifiers === Qt.NoModifier))) {
            if (!event.isAutoRepeat) grid.currentItem.bookmark.clicked()
            event.accepted = true
        }
    }
    readonly property var modes: [qsTr("All"), qsTr("Favorites"), qsTr("Popular"), qsTr("New releases"),
                                  qsTr("Action"), qsTr("RPG"), qsTr("Strategy"),
                                  qsTr("Racing"), qsTr("Adventure"), qsTr("Casual"),
                                  qsTr("Free to play"), qsTr("Multiplayer"), qsTr("Two-player")]
    readonly property string query: search.text.trim()
    readonly property bool shortQuery: Api.shortGameQuery(mode, query)

    // GridView can reposition the selection while StackView hides this page.
    property var hiddenPosition: null
    onVisibleChanged: {
        if (!grid || !catalog) return
        if (!visible) hiddenPosition = grid.capturePosition(page.idAt)
        else if (hiddenPosition) Qt.callLater(restoreAfterReturn)
    }
    function restoreAfterReturn() {
        if (!visible || !hiddenPosition) return
        grid.restorePosition(hiddenPosition, page.idAt)
        hiddenPosition = null
    }

    function loadGames() {
        hiddenPosition = null
        if (shortQuery) {
            catalog.clear()
            return
        }
        catalog.start({ query: query, mode: mode })
        grid.positionViewAtBeginning()
    }

    function refresh() {
        if (!shortQuery && !searchDelay.running) catalog.refresh()
    }

    function resetFilters() {
        mode = 0
        search.clear()
        searchDelay.stop()
        categories.contentX = 0
        entryFocus = search
        search.forceActiveFocus(Qt.TabFocusReason)
        loadGames()
    }

    function idAt(index) { return catalog.rows.get(index).record.id }

    function selectMode(index) {
        if (mode === index) return
        mode = index
        searchDelay.stop()
        loadGames()
    }

    FogHubData {
        id: catalog
        objectName: "gameCatalog"
        kind: "games"
        property var savedPosition: null
        onReplacing: savedPosition = grid.capturePosition(page.idAt)
        onReplaced: {
            grid.restorePosition(savedPosition, page.idAt)
            savedPosition = null
        }
    }
    Timer { id: searchDelay; interval: 300; onTriggered: page.loadGames() }
    Component.onCompleted: loadGames()

    ColumnLayout {
        anchors.top: parent.top
        anchors.topMargin: page.width < 640 ? 16 : 24
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: page.desktopBodyWidth
        spacing: 16

        GridLayout {
            Layout.fillWidth: true
            columns: page.width >= 640 ? 2 : 1
            columnSpacing: 24
            rowSpacing: 12
            Text {
                Layout.fillWidth: true
                text: qsTr("Games")
                font.pixelSize: page.width < 640 ? 28 : 34
                font.weight: Font.Bold
                color: "#FFFFFF"
            }
            RowLayout {
                Layout.fillWidth: page.width < 640
                Layout.preferredWidth: page.width < 640 ? 1 : Math.min(426, page.width / 2)
                spacing: 6
                FogHubSearch {
                    id: search
                    objectName: "gameSearch"
                    Layout.fillWidth: true
                    placeholderText: qsTr("Search games")
                    onTextChanged: {
                        if (!catalog || !searchDelay) return
                        catalog.clear()
                        searchDelay.restart()
                    }
                    onMoveDown: chips.itemAt(page.modeIndex).forceActiveFocus(Qt.TabFocusReason)
                    onAccepted: {
                        if (searchDelay.running) {
                            searchDelay.stop()
                            page.loadGames()
                        } else grid.enter()
                    }
                    Keys.onRightPressed: function(event) {
                        if (cursorPosition === length && !selectedText && refreshButton.enabled)
                            refreshButton.forceActiveFocus(Qt.TabFocusReason)
                        else event.accepted = false
                    }
                }
                FogHubRefreshButton {
                    id: refreshButton
                    objectName: "gameRefresh"
                    enabled: !page.needsLogin && !catalog.busy && !searchDelay.running && !page.shortQuery
                    onClicked: page.refresh()
                    KeyNavigation.left: search
                    Keys.onDownPressed: chips.itemAt(page.modeIndex).forceActiveFocus(Qt.TabFocusReason)
                }
            }
        }

        Flickable {
            id: categories
            Layout.fillWidth: true
            Layout.preferredHeight: chipsRow.height + (contentWidth > width ? 12 : 0)
            contentWidth: chipsRow.width
            contentHeight: chipsRow.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            flickableDirection: Flickable.HorizontalFlick
            ScrollBar.horizontal: ScrollBar {
                policy: categories.contentWidth > categories.width ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                height: 6
                padding: 0
                contentItem: Rectangle {
                    implicitHeight: 4
                    radius: 2
                    color: "#50545C"
                }
                background: Item {}
            }
            Row {
                id: chipsRow
                spacing: 7
                Repeater {
                    id: chips
                    model: page.modes
                    FogHubButton {
                        text: modelData
                        height: 36
                        implicitWidth: contentItem.implicitWidth + 26
                        objectName: "gameMode" + page.modeIds[index]
                        accent: page.modeIndex === index
                        Accessible.checkable: true
                        Accessible.checked: accent
                        onClicked: page.selectMode(page.modeIds[index])
                        onActiveFocusChanged: {
                            if (!activeFocus) return
                            if (x < categories.contentX) categories.contentX = x
                            else if (x + width > categories.contentX + categories.width)
                                categories.contentX = x + width - categories.width
                        }
                        Keys.onLeftPressed: chips.itemAt(Math.max(0, index - 1)).forceActiveFocus(Qt.TabFocusReason)
                        Keys.onRightPressed: chips.itemAt(Math.min(chips.count - 1, index + 1)).forceActiveFocus(Qt.TabFocusReason)
                        Keys.onUpPressed: search.forceActiveFocus(Qt.TabFocusReason)
                        Keys.onDownPressed: grid.enter()
                    }
                }
            }
        }

        Text {
            Layout.fillWidth: true
            visible: catalog.favoriteError !== 0 || (catalog.failed && catalog.refreshing && catalog.rows.count > 0)
            text: catalog.favoriteError ? qsTr("Couldn’t update favorites. Try again.") : qsTr("Couldn’t refresh games.")
            color: "#FF958D"
            font.pixelSize: 15
            wrapMode: Text.Wrap
        }

        FogHubGrid {
            id: grid
            objectName: "gameGrid"
            Layout.fillWidth: true
            Layout.fillHeight: true
            columns: page.width < 640 ? Math.max(1, Math.floor((width + 12) / 158))
                                      : Math.max(3, Math.floor((width + 12) / 240))
            // Match the catalog's 460 × 215 banners and reserve the same caption area in every row.
            readonly property int bannerHeight: Math.round((cellWidth - 12) * 215 / 460)
            cellHeight: bannerHeight + 99
            upTarget: chips.count > page.modeIndex ? chips.itemAt(page.modeIndex) : null
            model: catalog.rows
            busy: catalog.busy || (searchDelay.running && !page.shortQuery)
            failed: catalog.failed && (!catalog.refreshing || !catalog.rows.count)
            more: catalog.more && !catalog.refreshing
            automaticPages: true
            emptyText: page.needsLogin ? qsTr("Sign in to see your favorite games.") :
                       page.mode === 12 && !page.query ? qsTr("No favorites yet. Use the bookmark on a game to save it.") :
                       page.shortQuery ? qsTr("Enter at least 3 characters to search all games.")
                                       : qsTr("No games found.")
            emptyActionText: page.needsLogin ? qsTr("Sign in") :
                             page.mode === 12 && !page.query ? qsTr("All games") :
                             !page.shortQuery && (page.mode !== 0 || page.query.length > 0) ? qsTr("Reset") : ""
            onEmptyActionRequested: {
                if (page.needsLogin) stackView.push("qrc:/gui/FogHubProfile.qml", {returnAfterSignIn: true})
                else page.resetFilters()
            }
            onRequested: catalog.fetch()
            onChosen: function(row) {
                var game = catalog.rows.get(row).record
                page.entryFocus = grid
                stackView.push("qrc:/gui/FogHubGame.qml", { gameId: game.id, gameName: game.name })
            }
            delegate: Item {
                width: grid.cellWidth
                height: grid.cellHeight
                property alias bookmark: saveButton
                AbstractButton {
                    id: tile
                    width: parent.width - 12
                    height: parent.height - 12
                    hoverEnabled: true
                    focusPolicy: Qt.NoFocus
                    Accessible.name: record.name
                    onClicked: grid.choose(index)
                    background: Rectangle {
                        color: tile.hovered ? "#33373F" : "#282B31"
                        radius: 8
                    }
                    FogHubArt {
                        id: cover
                        width: parent.width
                        height: grid.bannerHeight
                        fillMode: Image.PreserveAspectFit
                        fallbackUrl: record.fallbackImage || ""
                        artworkUrl: record.image || ""
                    }
                    Text {
                        x: 12; y: cover.height + 8
                        width: parent.width - 24
                        text: record.name
                        textFormat: Text.PlainText
                        color: "#FFFFFF"
                        font.pixelSize: 16
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Text {
                        x: 12; y: cover.height + 33
                        width: parent.width - 24
                        text: record.genre || ""
                        textFormat: Text.PlainText
                        color: "#BCBEC5"
                        font.pixelSize: 13
                        elide: Text.ElideRight
                    }
                    Row {
                        x: 12
                        anchors.bottom: parent.bottom
                        anchors.bottomMargin: 9
                        spacing: 6
                        visible: record.count !== null && record.count !== undefined
                        Image {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 14; height: 14
                            source: "../res/desktop_windows-48px.svg"
                            opacity: 0.8
                        }
                        Text {
                            text: record && parent.visible ? qsTr("PCs · %1").arg(record.count) : ""
                            color: "#83EACE"
                            font.pixelSize: 13
                            font.weight: Font.Medium
                        }
                    }
                    Rectangle {
                        anchors.fill: parent
                        radius: 8
                        color: "transparent"
                        border.color: "#83EACE"
                        border.width: grid.activeFocus && grid.currentIndex === index ? 3 : 0
                    }
                    ToolTip.visible: hovered && titleMetrics.advanceWidth > width - 24
                    ToolTip.delay: 700
                    ToolTip.text: record.name
                    TextMetrics { id: titleMetrics; font.pixelSize: 16; text: record.name }
                }
                FogHubGameBookmark {
                    id: saveButton
                    x: tile.width - width - 8
                    y: 8
                    sourceData: catalog
                    game: record
                    compact: true
                }
            }
        }
    }
}
