import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3
import FogHubAccount 1.0 as Backend
import "FogHubApi.js" as Api

FogHubPage {
    id: page
    property int pcId
    property int gameId
    property string gameName
    property string pcName
    property bool openedSchedule: false
    readonly property var pc: library.value ? library.value.pc : null
    readonly property var games: library.value ? library.value.games : []
    readonly property var matches: {
        var term = search.text.trim().toLowerCase()
        return term ? games.filter(function(game) {
            return game.name.toLowerCase().indexOf(term) !== -1
        }) : games
    }
    readonly property bool compact: bodyWidth < 740
    readonly property bool menuRefreshEnabled: !library.busy
    function refreshFromMenu() { if (menuRefreshEnabled) library.refresh() }
    function gameIdAt(index) { return matches[index] ? matches[index].id : 0 }
    objectName: (pc && pc.name) || pcName || qsTr("PC #%1").arg(pcId)
    entryFocus: library.value ? (openedSchedule && scheduleButton.visible ? scheduleButton : termsButton) :
                                (library.failed ? state.action : page)

    FogHubData {
        id: library
        kind: "library"
        property var savedPosition: null
        property bool hadScheduleFocus: false
        onReplacing: {
            savedPosition = list.capturePosition(page.gameIdAt)
            hadScheduleFocus = scheduleButton.activeFocus
        }
        onReplaced: {
            list.forceLayout()
            list.restorePosition(savedPosition, page.gameIdAt)
            savedPosition = null
            if (hadScheduleFocus && !scheduleButton.visible) termsButton.forceActiveFocus(Qt.TabFocusReason)
            else if (!list.count && list.activeFocus) search.forceActiveFocus(Qt.TabFocusReason)
        }
    }
    Component.onCompleted: library.start({ id: pcId })

    GridLayout {
        anchors.top: parent.top
        anchors.topMargin: page.width < 640 ? 16 : 24
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(1200, page.bodyWidth)
        columns: page.compact ? 1 : 2
        columnSpacing: 28
        rowSpacing: 16
        visible: !!library.value

        Rectangle {
            id: summary
            Layout.alignment: Qt.AlignTop
            Layout.preferredWidth: page.compact ? 1 : Math.max(240, parent.width * 0.28)
            Layout.fillWidth: page.compact
            Layout.preferredHeight: specs.implicitHeight + (page.compact ? 28 : 44)
            color: "#10393F"
            radius: 10
            ColumnLayout {
                id: specs
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: page.compact ? 16 : 22
                spacing: page.compact ? 3 : 8
                Text {
                    Layout.fillWidth: true
                    text: page.pc ? page.pc.name : page.pcName
                    textFormat: Text.PlainText
                    color: "#FFFFFF"
                    font.pixelSize: page.compact ? 22 : 28
                    font.weight: Font.Bold
                    elide: Text.ElideRight
                }
                RowLayout {
                    Layout.fillWidth: true
                    visible: !!status.text
                    spacing: 6
                    Rectangle {
                        visible: !!page.statusText(page.pc)
                        width: 7; height: 7; radius: 4
                        color: page.pc && page.pc.statusCode === 5 ? "#F8BF55" : "#83EACE"
                    }
                    Text {
                        id: status
                        Layout.fillWidth: true
                        text: page.pc ? [page.statusText(page.pc), page.pc.region].filter(Boolean).join(" · ") : ""
                        textFormat: Text.PlainText
                        color: "#D5EAE7"
                        font.pixelSize: 14
                        elide: Text.ElideRight
                    }
                }
                Text {
                    Layout.fillWidth: true
                    visible: !!text
                    text: page.pc ? page.pc.gpu : ""
                    textFormat: Text.PlainText
                    color: "#D5EAE7"
                    font.pixelSize: 14
                    elide: Text.ElideRight
                }
                RowLayout {
                    visible: !!modes.text || mic.visible
                    Layout.fillWidth: true
                    spacing: 6
                    Image {
                        visible: !!modes.text
                        source: "../res/foghub_screen.svg"
                        Layout.preferredWidth: 18
                        Layout.preferredHeight: 18
                    }
                    Text {
                        id: modes
                        text: Api.displayModes(page.pc)
                        textFormat: Text.PlainText
                        color: "#83EACE"
                        font.pixelSize: 14
                        elide: Text.ElideRight
                        Layout.fillWidth: true
                    }
                    Image {
                        id: mic
                        visible: !!page.pc && page.pc.microphone === true
                        source: "../res/foghub_mic.svg"
                        Layout.preferredWidth: 18
                        Layout.preferredHeight: 18
                        Accessible.name: qsTr("FH microphone")
                    }
                    Text {
                        visible: mic.visible && summary.width >= 290
                        text: qsTr("Microphone")
                        color: "#D5EAE7"
                        font.pixelSize: 14
                    }
                }
                Text {
                    Layout.topMargin: page.compact ? 0 : 6
                    visible: !!text
                    text: page.hourlyRate(page.pc)
                    color: "#FFFFFF"
                    font.pixelSize: page.compact ? 20 : 26
                    font.weight: Font.Bold
                }
                GridLayout {
                    id: actions
                    Layout.topMargin: 6
                    Layout.fillWidth: true
                    columns: page.compact && width >= 280 && scheduleButton.visible ? 2 : 1
                    columnSpacing: 8
                    rowSpacing: 6
                    FogHubButton {
                        id: termsButton
                        objectName: "rentalTermsButton"
                        Layout.fillWidth: true
                        text: qsTr("Rental terms")
                        accent: true
                        onClicked: {
                            if (!page.pc || page.StackView.view.currentItem !== page) return
                            page.openedSchedule = false
                            var selected = page.games.filter(function(game) { return game.id === page.gameId })[0]
                            stackView.push("qrc:/gui/FogHubRentalTerms.qml", {
                                pcId: page.pcId, gameId: page.gameId,
                                gameName: (selected && selected.name) || page.gameName,
                                libraryGame: selected || null,
                                pcName: page.pc.name || page.pcName,
                                pc: page.pc, account: Backend.FogHubAccount
                            })
                        }
                        KeyNavigation.right: scheduleButton.visible && actions.columns === 2 ? scheduleButton : search
                        KeyNavigation.down: scheduleButton.visible && actions.columns === 1 ? scheduleButton : search
                    }
                    FogHubButton {
                        id: scheduleButton
                        objectName: "librarySchedule"
                        Layout.fillWidth: true
                        visible: !!page.pc && page.pc.bookingEnabled === true
                        text: qsTr("Schedule")
                        leadingIcon: "../res/foghub_calendar.svg"
                        onClicked: {
                            if (!visible || page.StackView.status !== StackView.Active) return
                            page.openedSchedule = true
                            stackView.push("qrc:/gui/FogHubBookings.qml", {
                                pcId: page.pcId, pcName: page.pc.name || page.pcName, account: Backend.FogHubAccount
                            })
                        }
                        KeyNavigation.left: termsButton
                        KeyNavigation.up: termsButton
                        KeyNavigation.right: search
                        KeyNavigation.down: search
                    }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 12
            Text {
                objectName: "libraryRefreshError"
                Layout.fillWidth: true
                visible: library.failed && !!library.value
                text: qsTr("Couldn’t refresh this PC’s library. Use Refresh to try again.")
                color: "#FF958D"
                wrapMode: Text.Wrap
            }
            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Games on this PC")
                    font.pixelSize: page.compact ? 21 : 28
                    font.weight: Font.Bold
                    color: "#FFFFFF"
                    wrapMode: Text.Wrap
                }
                Text {
                    text: search.text.trim() ? qsTr("%1 of %2").arg(page.matches.length).arg(page.games.length)
                                             : String(page.games.length)
                    font.pixelSize: 14
                    color: "#BCBEC5"
                }
            }
            FogHubSearch {
                id: search
                objectName: "librarySearch"
                Layout.fillWidth: true
                placeholderText: qsTr("Find a game on this PC")
                KeyNavigation.up: scheduleButton.visible ? scheduleButton : termsButton
                onMoveDown: list.enter()
                onAccepted: list.enter()
            }
            FogHubGrid {
                id: list
                objectName: "libraryGameGrid"
                Layout.fillWidth: true
                Layout.fillHeight: true
                upTarget: search
                model: page.matches
                cellHeight: 65
                emptyText: page.games.length ? qsTr("No games found.") : qsTr("This PC has no listed games.")
                delegate: Rectangle {
                    width: list.cellWidth - 8
                    height: list.cellHeight - 2
                    color: "#282B31"
                    radius: 6
                    border.width: list.activeFocus && list.currentIndex === index ? 2 : 0
                    border.color: "#83EACE"
                    Accessible.role: Accessible.ListItem
                    Accessible.name: [modelData.name, modelData.launcher].filter(Boolean).join(", ")
                    FogHubArt {
                        id: thumbnail
                        x: 8
                        anchors.verticalCenter: parent.verticalCenter
                        width: 84; height: 47
                        artworkUrl: modelData.image || ""
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        x: thumbnail.x + thumbnail.width + 12
                        width: parent.width - x - 12
                        spacing: 3
                        Text {
                            width: parent.width
                            text: modelData.name
                            textFormat: Text.PlainText
                            font.pixelSize: 16
                            font.weight: Font.DemiBold
                            color: "#FFFFFF"
                            elide: Text.ElideRight
                        }
                        Row {
                            visible: !!modelData.launcher || modelData.fhCloud === true
                            width: parent.width
                            spacing: 6
                            Image {
                                visible: !!modelData.launcher
                                width: 16; height: 16
                                source: Api.launcherIcon(modelData.launcher)
                            }
                            Text {
                                width: Math.max(0, parent.width - 22 - (cloud.visible ? 22 : 0))
                                text: modelData.launcher || ""
                                textFormat: Text.PlainText
                                font.pixelSize: 13
                                color: "#BCBEC5"
                                elide: Text.ElideRight
                            }
                            Image {
                                id: cloud
                                visible: modelData.fhCloud === true
                                width: 16; height: 16
                                source: "../res/foghub_cloud.svg"
                                Accessible.name: qsTr("FH Cloud")
                            }
                        }
                    }
                }
            }
        }
    }
    FogHubState {
        id: state
        visible: !library.value && (library.busy || library.failed)
        anchors.centerIn: parent
        width: page.bodyWidth
        busy: library.busy
        failed: library.failed
        onRequested: library.fetch()
    }
}
