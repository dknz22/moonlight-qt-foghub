import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3
import FogHubAccount 1.0 as Accounts
import "FogHubApi.js" as Api

FogHubPage {
    id: page
    property int gameId
    property string gameName
    property url gameImage
    property string gameGenre
    property var account: Accounts.FogHubAccount
    property bool favoritesOnly: false
    property bool initialized: false
    property bool needsFavoriteRead: true
    property bool returningToRow: false
    property bool returningToBookmark: false
    property Item controlsEntry: search
    property var snapshot: null
    readonly property var favorites: account ? account.favorites || null : null
    readonly property bool signedIn: !!account && account.state === "signedIn"
    readonly property bool guest: favoritesOnly && !signedIn
    readonly property bool favoriteScope: favoritesOnly && signedIn && !!favorites &&
                                         favorites.listGameId === gameId && favorites.listQuery === search.text.trim()
    readonly property bool busy: searchDelay.running || (favoritesOnly ? favoriteScope && favorites.listState === "loading" : catalog.busy)
    readonly property bool failed: favoritesOnly ? favoriteScope && favorites.listState === "error" : catalog.failed
    property var filters: ({ regionId: 0, maxPing: null, maxPrice: null, minRating: null, order: "foghub" })
    property string selectedRegionName: ""
    readonly property var regions: {
        var choices = snapshot ? snapshot.regions.map(function(r) {
            return { id: r.id, name: r.name || qsTr("Region %1").arg(r.id) }
        }) : []
        if (filters.regionId && !choices.some(function(r) { return r.id === filters.regionId })) {
            return choices.concat([{ id: filters.regionId, name: selectedRegionName }])
        }
        return choices
    }
    readonly property var matchingComputers: snapshot ? Api.filterComputers(snapshot.items, filters) : []
    readonly property int filterCount: (filters.regionId ? 1 : 0) + (filters.maxPing !== null ? 1 : 0) +
                                       (filters.maxPrice !== null ? 1 : 0) + (filters.minRating !== null ? 1 : 0) +
                                       (filters.order !== "foghub" ? 1 : 0)
    readonly property bool compact: desktopBodyWidth < 720
    readonly property bool tableLayout: desktopBodyWidth >= 1024
    objectName: qsTr("Computers")
    entryFocus: guest ? signIn : (returningToRow && list.count ? (returningToBookmark && list.currentItem ?
                list.currentItem.bookmarkButton : list) : controlsEntry)

    function rememberControl(control) {
        controlsEntry = control
        returningToRow = false
    }

    function resetRows() {
        returningToRow = returningToBookmark = false
        snapshot = null
        list.currentIndex = -1
        list.positionViewAtBeginning()
    }
    function idAt(index) { return matchingComputers[index] ? matchingComputers[index].id : 0 }
    function setSnapshot(value) {
        var position = snapshot && list.count ? list.capturePosition(idAt) : null
        snapshot = value
        var region = value.regions.filter(function(item) { return item.id === filters.regionId })[0]
        if (region) selectedRegionName = region.name
        list.forceLayout()
        if (position) list.restorePosition(position, idAt)
    }
    function acceptFavorites() {
        if (!needsFavoriteRead && favoriteScope && favorites.listState === "ready" && !searchDelay.running)
            setSnapshot({items: favorites.items, regions: favorites.regions})
    }
    function loadComputers() {
        if (!initialized) return
        searchDelay.stop()
        if (favoritesOnly) {
            if (signedIn && favorites) {
                needsFavoriteRead = false
                favorites.loadList(gameId, search.text.trim())
            }
        } else catalog.start({id: gameId, query: search.text.trim()})
    }
    function refreshComputers() {
        if (busy || guest) return
        if (favoritesOnly) loadComputers()
        else if (failed) catalog.retry()
        else catalog.refresh()
    }
    function selectCollection(onlyFavorites) {
        if (favoritesOnly === onlyFavorites) return
        searchDelay.stop()
        catalog.cancel()
        resetRows()
        favoritesOnly = onlyFavorites
        loadComputers()
    }
    function gameDetails() {
        var view = page.StackView.view
        var previous = view && page.StackView.index > 0 ? view.get(page.StackView.index - 1) : null
        if (previous && previous.gameId === gameId) stackView.pop()
        else stackView.push("qrc:/gui/FogHubGame.qml", {gameId: gameId, gameName: gameName, returnToComputers: true})
    }
    function openBookmark(index) {
        var pc = matchingComputers[index]
        if (!pc) return
        var y = list.contentY
        list.currentIndex = index
        list.contentY = y
        returningToBookmark = returningToRow = true
        stackView.push("qrc:/gui/FogHubBookmark.qml", {account: account, pcId: pc.id, pcName: pc.name})
    }

    function applyFilters(value) {
        var choice = regions.filter(function(r) { return r.id === value.regionId })[0]
        selectedRegionName = choice ? choice.name : ""
        filters = value
        list.currentIndex = -1
        list.positionViewAtBeginning()
    }

    FogHubData {
        id: catalog
        kind: "pcCatalog"
        onValueChanged: if (!page.favoritesOnly && value) page.setSnapshot(value)
    }
    Connections {
        target: page.favorites
        function onListChanged() { page.acceptFavorites() }
    }
    onSignedInChanged: {
        needsFavoriteRead = true
        if (!initialized || !favoritesOnly) return
        resetRows()
        selectedRegionName = ""
        if (!signedIn) filterDialog.dismiss()
        else if (visible) loadComputers()
    }
    onVisibleChanged: if (visible && initialized && favoritesOnly && signedIn) {
        if (needsFavoriteRead || !favoriteScope || favorites.listState === "idle") loadComputers()
        else if (!snapshot) acceptFavorites()
    }
    FogHubPcFilters {
        id: filterDialog
        regions: page.regions
        regionsBusy: page.busy
        regionsFailed: page.failed
        filters: page.filters
        onRegionsRequested: if (page.failed) page.refreshComputers()
        onApplied: function(value) { page.applyFilters(value) }
    }
    Timer { id: searchDelay; interval: 300; onTriggered: page.loadComputers() }
    Component.onCompleted: { initialized = true; loadComputers() }

    ColumnLayout {
        anchors.top: parent.top
        anchors.topMargin: page.width < 640 ? 16 : 24
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: page.desktopBodyWidth
        spacing: page.compact ? 8 : 12

        RowLayout {
            visible: page.tableLayout
            Layout.fillWidth: true
            spacing: 16
            Text {
                text: qsTr("Computers")
                color: "#FFFFFF"
                font.pixelSize: 26
                font.weight: Font.DemiBold
            }
            Text {
                visible: !!page.snapshot && !page.guest
                text: page.matchingComputers.length
                color: "#BCBEC5"
                font.pixelSize: 18
            }
            Item { Layout.fillWidth: true }
        }
        AbstractButton {
            id: gameButton
            objectName: "pcsGameDetails"
            visible: page.gameId > 0
            Layout.fillWidth: true
            Layout.preferredHeight: 58
            hoverEnabled: true
            activeFocusOnTab: true
            Accessible.name: page.gameName || qsTr("Game details")
            background: Rectangle {
                radius: 8
                color: gameButton.hovered ? "#33373F" : "#282B31"
                border.width: gameButton.activeFocus ? 2 : 1
                border.color: gameButton.activeFocus ? "#83EACE" : "#50545C"
            }
            onClicked: page.gameDetails()
            onActiveFocusChanged: if (activeFocus) page.rememberControl(this)
            Keys.onReturnPressed: clicked()
            Keys.onEnterPressed: clicked()
            KeyNavigation.down: page.guest ? favoriteButton : search
            contentItem: RowLayout {
                spacing: 12
                FogHubArt {
                    Layout.leftMargin: 8
                    Layout.preferredWidth: 84
                    Layout.preferredHeight: 48
                    artworkUrl: page.gameImage
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    Text {
                        Layout.fillWidth: true
                        color: "#FFFFFF"
                        font.pixelSize: page.compact ? 21 : 24
                        font.weight: Font.Bold
                        text: page.gameName
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: !!text
                        color: "#BCBEC5"
                        font.pixelSize: 13
                        text: page.gameGenre
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                    }
                }
                Text { Layout.rightMargin: 14; text: "›"; color: "#FFFFFF"; font.pixelSize: 24 }
            }
        }
        GridLayout {
            Layout.fillWidth: true
            columns: 3
            columnSpacing: page.tableLayout ? 12 : 8
            rowSpacing: 8
            RowLayout {
                Layout.row: 0
                Layout.column: 0
                Layout.columnSpan: page.tableLayout ? 1 : 2
                Layout.fillWidth: !page.tableLayout || page.guest
                spacing: page.tableLayout ? 2 : 8
                FogHubButton {
                    id: allButton
                    objectName: "pcsAll"
                    Layout.fillWidth: page.compact
                    Layout.preferredWidth: page.tableLayout ? 112 : 140
                    Layout.preferredHeight: page.tableLayout ? 44 : 40
                    text: qsTr("All")
                    accent: !page.favoritesOnly
                    Accessible.role: Accessible.PageTab
                    Accessible.selected: accent
                    onClicked: page.selectCollection(false)
                    onActiveFocusChanged: if (activeFocus) page.rememberControl(this)
                    KeyNavigation.right: favoriteButton
                    KeyNavigation.up: gameButton.visible ? gameButton : null
                    Keys.onDownPressed: if (page.guest) signIn.forceActiveFocus(Qt.TabFocusReason)
                                        else if (page.tableLayout) list.enter()
                                        else search.forceActiveFocus(Qt.TabFocusReason)
                }
                FogHubButton {
                    id: favoriteButton
                    objectName: "pcsFavorites"
                    Layout.fillWidth: page.compact
                    Layout.preferredWidth: page.tableLayout ? 112 : 140
                    Layout.preferredHeight: page.tableLayout ? 44 : 40
                    text: qsTr("Favorites")
                    accent: page.favoritesOnly
                    Accessible.role: Accessible.PageTab
                    Accessible.selected: accent
                    onClicked: page.selectCollection(true)
                    onActiveFocusChanged: if (activeFocus) page.rememberControl(this)
                    KeyNavigation.left: allButton
                    KeyNavigation.right: page.guest ? null : page.tableLayout ? search : refresh
                    KeyNavigation.tab: page.guest ? signIn : (page.tableLayout || !refresh.enabled ? search : refresh)
                    KeyNavigation.up: gameButton.visible ? gameButton : null
                    Keys.onDownPressed: if (page.guest) signIn.forceActiveFocus(Qt.TabFocusReason)
                                        else if (page.tableLayout) list.enter()
                                        else search.forceActiveFocus(Qt.TabFocusReason)
                }
                Item { Layout.fillWidth: true; visible: !page.compact && (!page.tableLayout || page.guest) }
            }
            FogHubRefreshButton {
                id: refresh
                objectName: "pcsRefresh"
                Layout.row: 0
                Layout.column: 2
                Layout.preferredHeight: page.tableLayout ? 44 : 40
                visible: !page.guest
                enabled: !page.busy
                onClicked: page.refreshComputers()
                onActiveFocusChanged: if (activeFocus) page.rememberControl(this)
                KeyNavigation.left: page.tableLayout ? filterButton : favoriteButton
                KeyNavigation.tab: page.tableLayout ? list : search
                KeyNavigation.up: gameButton.visible ? gameButton : null
                Keys.onDownPressed: if (page.tableLayout) list.enter()
                                    else filterButton.forceActiveFocus(Qt.TabFocusReason)
            }
            GridLayout {
                Layout.row: page.tableLayout ? 0 : 1
                Layout.column: page.tableLayout ? 1 : 0
                Layout.columnSpan: page.tableLayout ? 1 : 3
                Layout.fillWidth: true
                visible: !page.guest
                columns: page.compact ? 2 : 3
                columnSpacing: 8
                rowSpacing: 8
                FogHubSearch {
                    id: search
                    objectName: "pcsSearch"
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.preferredWidth: 220
                    Layout.columnSpan: page.compact ? 2 : 1
                    placeholderText: qsTr("Search PCs by name")
                    onActiveFocusChanged: if (activeFocus) page.rememberControl(this)
                    onTextChanged: {
                        if (!catalog || !searchDelay) return
                        page.resetRows()
                        if (!page.favoritesOnly) catalog.clear()
                        searchDelay.restart()
                    }
                    onMoveDown: if (page.tableLayout) list.enter()
                                else regionButton.forceActiveFocus(Qt.TabFocusReason)
                    KeyNavigation.up: page.tableLayout ? (gameButton.visible ? gameButton : null) :
                                                         (page.favoritesOnly ? favoriteButton : allButton)
                    Keys.onLeftPressed: function(event) {
                        if (page.tableLayout && cursorPosition === 0 && !selectedText && !event.modifiers)
                            favoriteButton.forceActiveFocus(Qt.TabFocusReason)
                        else event.accepted = false
                    }
                    Keys.onRightPressed: function(event) {
                        if (page.tableLayout && cursorPosition === length && !selectedText && !event.modifiers)
                            regionButton.forceActiveFocus(Qt.TabFocusReason)
                        else event.accepted = false
                    }
                    onAccepted: {
                        if (searchDelay.running) {
                            searchDelay.stop()
                            page.loadComputers()
                        } else {
                            list.enter()
                        }
                    }
                }
                FogHubButton {
                    id: regionButton
                    objectName: "pcsRegion"
                    Layout.fillWidth: page.compact
                    Layout.preferredWidth: Math.min(230, Math.max(130, implicitWidth))
                    Layout.preferredHeight: 44
                    text: page.filters.regionId ? page.selectedRegionName || qsTr("Region %1").arg(page.filters.regionId)
                                                : qsTr("All regions")
                    Accessible.name: qsTr("Region: %1").arg(text)
                    leadingIcon: "../res/foghub_region.svg"
                    marked: page.filters.regionId !== 0
                    onClicked: filterDialog.openRegions()
                    onActiveFocusChanged: if (activeFocus) page.rememberControl(this)
                    Keys.onUpPressed: search.forceActiveFocus(Qt.TabFocusReason)
                    Keys.onRightPressed: filterButton.forceActiveFocus(Qt.TabFocusReason)
                    Keys.onLeftPressed: search.forceActiveFocus(Qt.TabFocusReason)
                    Keys.onDownPressed: list.enter()
                }
                FogHubButton {
                    id: filterButton
                    objectName: "pcsFilters"
                    Layout.preferredHeight: 44
                    text: page.filterCount ? qsTr("Filters (%1)").arg(page.filterCount) : qsTr("Filters")
                    leadingIcon: "../res/foghub_filters.svg"
                    marked: page.filterCount > 0
                    onClicked: filterDialog.openFilters()
                    onActiveFocusChanged: if (activeFocus) page.rememberControl(this)
                    Keys.onUpPressed: search.forceActiveFocus(Qt.TabFocusReason)
                    Keys.onLeftPressed: regionButton.forceActiveFocus(Qt.TabFocusReason)
                    KeyNavigation.right: page.tableLayout ? refresh : null
                    KeyNavigation.tab: page.tableLayout && refresh.enabled ? refresh : list
                    Keys.onDownPressed: list.enter()
                }
            }
        }
        Text {
            visible: !page.tableLayout && !!page.snapshot && !page.guest
            text: qsTr("Computers · %1").arg(page.matchingComputers.length)
            font.pixelSize: 14
            color: "#BCBEC5"
        }
        Column {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 20
            visible: page.guest
            spacing: 12
            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                color: "#BCBEC5"
                font.pixelSize: 16
                text: qsTr("Sign in to see your favorite computers.")
            }
            FogHubButton {
                id: signIn
                objectName: "pcsSignIn"
                anchors.horizontalCenter: parent.horizontalCenter
                text: qsTr("Sign in to FogHub")
                accent: true
                onClicked: stackView.push("qrc:/gui/FogHubProfile.qml", {returnAfterSignIn: true})
                KeyNavigation.up: favoriteButton
            }
        }
        Item { Layout.fillHeight: true; visible: page.guest }

        Rectangle {
            objectName: "pcsColumnHeaders"
            visible: page.tableLayout && !page.guest && list.hasRows
            Layout.fillWidth: true
            Layout.preferredHeight: 40
            Layout.topMargin: 4
            Layout.bottomMargin: -12
            radius: 6
            color: "#2B2E35"
            FogHubPcColumns { anchors.fill: parent; gameScope: page.gameId > 0 }
        }
        FogHubGrid {
            id: list
            objectName: "pcsList"
            visible: !page.guest
            Layout.fillWidth: true
            Layout.fillHeight: true
            upTarget: regionButton
            cellHeight: page.tableLayout ? 58 : page.compact ? 142 : 98
            model: page.matchingComputers
            busy: page.busy
            failed: page.failed
            emptyText: page.favoritesOnly && !search.text.trim() && !page.filterCount ? qsTr("No favorite computers.") :
                                                                                       qsTr("No matching computers.")
            onRequested: page.refreshComputers()
            rightTarget: currentItem ? currentItem.bookmarkButton : null
            onChosen: function(row) {
                var pc = page.matchingComputers[row]
                page.returningToBookmark = false
                page.returningToRow = true
                stackView.push("qrc:/gui/FogHubLibrary.qml", { pcId: pc.id, pcName: pc.name,
                               gameId: page.gameId, gameName: page.gameName })
            }
            delegate: AbstractButton {
                id: rowButton
                readonly property var record: modelData
                objectName: "pcsRow" + record.id
                property alias bookmarkButton: bookmark
                width: list.cellWidth - (page.tableLayout ? 0 : 8)
                height: list.cellHeight - (page.tableLayout ? 0 : 8)
                focusPolicy: Qt.NoFocus
                hoverEnabled: true
                Accessible.name: [record.name, page.statusText(record), record.region,
                                   record.gpu, Api.displayModes(record), record.cpu, record.launcher,
                                   record.microphone ? qsTr("FH microphone") : "",
                                   record.fhCloud ? qsTr("FH Cloud") : "",
                                   record.bookingEnabled ? qsTr("Booking supported") : "",
                                   page.hourlyRate(record)].filter(Boolean).join(", ")
                onClicked: list.choose(index)
                background: Rectangle {
                    radius: page.tableLayout && !border.width ? 0 : 8
                    color: rowButton.hovered ? "#33373F" : page.tableLayout ? "#25282E" : "#282B31"
                    border.width: list.activeFocus && list.currentIndex === index ? 2 : 0
                    border.color: "#83EACE"
                }
                Rectangle {
                    visible: page.tableLayout && !(list.activeFocus && list.currentIndex === index)
                    anchors.bottom: parent.bottom
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    height: 1
                    color: "#43474F"
                }
                Loader {
                    active: page.tableLayout
                    anchors.fill: parent
                    sourceComponent: FogHubPcColumns {
                        record: rowButton.record
                        gameScope: page.gameId > 0
                        status: page.statusText(rowButton.record)
                        price: page.hourlyRate(rowButton.record)
                    }
                }
                Image {
                    id: monitor
                    visible: !page.tableLayout
                    x: 16; y: page.compact ? 12 : (parent.height - height) / 2
                    width: 24; height: 24
                    source: "../res/desktop_windows-48px.svg"
                }
                Loader {
                    active: !page.tableLayout
                    x: identity.x
                    y: parent.height - 29
                    width: page.compact ? parent.width - x - 16 : identity.width
                    sourceComponent: RowLayout {
                        spacing: 6
                        Text {
                            objectName: "compactPcModes"
                            Layout.fillWidth: true
                            text: Api.displayModes(rowButton.record)
                            color: "#83EACE"
                            textFormat: Text.PlainText
                            font.pixelSize: 13
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        FogHubPcTags {
                            record: rowButton.record
                            gameScope: page.gameId > 0
                            iconSize: 17
                        }
                    }
                }
                Column {
                    id: identity
                    visible: !page.tableLayout
                    x: monitor.x + monitor.width + 12
                    y: 9
                    width: page.compact ? bookmark.x - x - 6 : Math.max(212, parent.width * 0.28)
                    spacing: 3
                    Text {
                        width: parent.width
                        text: record.name
                        textFormat: Text.PlainText
                        color: "#FFFFFF"
                        font.pixelSize: 18
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Row {
                        width: parent.width
                        spacing: 6
                        Rectangle {
                            visible: !!page.statusText(record)
                            anchors.verticalCenter: parent.verticalCenter
                            width: 6; height: 6; radius: 3
                            color: record.statusCode === 1 ? "#83EACE" :
                                   record.statusCode === 5 ? "#F8BF55" : "#BCBEC5"
                        }
                        Text {
                            width: parent.width - 12
                            text: [page.statusText(record), record.region].filter(Boolean).join(" · ")
                            textFormat: Text.PlainText
                            color: "#BCBEC5"
                            font.pixelSize: 13
                            elide: Text.ElideRight
                        }
                    }
                }
                Column {
                    id: hardware
                    visible: !page.tableLayout
                    x: page.compact ? identity.x : identity.x + identity.width + 8
                    y: page.compact ? 57 : (parent.height - height) / 2
                    width: Math.max(0, metrics.x - x - 10)
                    spacing: 3
                    Repeater {
                        model: [record.gpu || "", record.cpu || ""]
                        Text {
                            visible: !!text
                            width: hardware.width
                            text: modelData
                            textFormat: Text.PlainText
                            color: index === 0 ? "#FFFFFF" : "#BCBEC5"
                            font.pixelSize: 14
                            elide: Text.ElideRight
                        }
                    }
                }
                Column {
                    id: metrics
                    visible: !page.tableLayout
                    anchors.right: parent.right
                    anchors.rightMargin: page.compact ? 16 : 58
                    y: page.compact ? 57 : (parent.height - height) / 2
                    spacing: 3
                    Text {
                        anchors.right: parent.right
                        visible: !!text
                        text: page.hourlyRate(record)
                        color: "#FFFFFF"
                        font.weight: Font.Bold
                        font.pixelSize: 17
                    }
                    Text {
                        anchors.right: parent.right
                        visible: !!text
                        text: {
                            var parts = []
                            if (record.ping !== null && record.ping !== undefined)
                                parts.push(qsTr("%1 ms").arg(record.ping))
                            if (record.rating !== null && record.rating !== undefined)
                                parts.push("★ " + Number(record.rating).toLocaleString(Qt.locale(), 'f', 1))
                            return parts.join(" · ")
                        }
                        color: "#BCBEC5"
                        font.pixelSize: 13
                    }
                }
                FogHubBookmarkButton {
                    id: bookmark
                    objectName: "pcsBookmark" + record.id
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    y: page.compact ? 4 : (parent.height - height) / 2
                    pcName: record.name
                    pcId: record.id
                    favorites: page.signedIn ? page.favorites : null
                    bookmarked: page.favoritesOnly || (!!favorites && favorites.revision >= 0 && favorites.membership(pcId) === "yes")
                    activeFocusOnTab: list.currentIndex === index
                    onClicked: page.openBookmark(index)
                    Keys.onLeftPressed: {
                        page.returningToBookmark = false
                        rowButton.forceActiveFocus(Qt.TabFocusReason)
                    }
                    Keys.onUpPressed: {
                        if (index > 0) list.currentIndex = index - 1
                        else { regionButton.forceActiveFocus(Qt.TabFocusReason); return }
                        if (list.currentItem) list.currentItem.bookmarkButton.forceActiveFocus(Qt.TabFocusReason)
                    }
                    Keys.onDownPressed: {
                        if (index + 1 < list.count) list.currentIndex = index + 1
                        if (list.currentItem) list.currentItem.bookmarkButton.forceActiveFocus(Qt.TabFocusReason)
                    }
                }
            }
        }
    }
}
