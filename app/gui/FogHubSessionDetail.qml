import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3

FogHubHistoryPage {
    id: page
    objectName: qsTr("Session")
    property var history
    property var sessionId
    property var pcId
    property bool fromProfile: false
    property bool openedEndAction: false
    property bool openedRepeatAction: false
    property bool returningFromBookmark: false
    StackView.onActivated: if (returningFromBookmark) {
        returningFromBookmark = false
        Qt.callLater(function() { if (page.ready && page.StackView.status === StackView.Active) bookmark.forceActiveFocus(Qt.TabFocusReason) })
    }
    rentalAccount: history ? history.account : null
    onRentalEnded: function(endedSessionId, endedPcId) {
        if (!sessionEnded && endedSessionId === sessionId && endedPcId === pcId)
            history.loadDetail(sessionId, pcId)
    }
    readonly property var record: history ? history.detail : null
    readonly property bool sessionEnded: !history || !history.account || history.account.state !== "signedIn" ||
                                         history.detailError === "session"
    readonly property bool ready: !sessionEnded && record && record.id === sessionId && record.pc_id === pcId
    readonly property bool menuRefreshEnabled: StackView.status === StackView.Active && !sessionEnded &&
                                               !history.detailBusy && sessionId > 0 && pcId > 0
    function refreshFromMenu() {
        if (menuRefreshEnabled) history.loadDetail(sessionId, pcId)
    }
    Connections {
        target: page.history ? page.history.account : null
        function onReviewSaved(savedSessionId, savedPcId) {
            if (!page.sessionEnded && savedSessionId === page.sessionId && savedPcId === page.pcId)
                page.history.loadDetail(page.sessionId, page.pcId)
        }
    }
    signal relatedRequested(var filters)
    signal profileRequested()
    entryFocus: resumeRental.visible ? (openedEndAction ? endRental : resumeRental) :
                ready ? (rentAgain.visible && openedRepeatAction ? rentAgain :
                         reviewAction.visible && !openedEndAction ? reviewAction : relatedPc) :
                        (feedback.visible && action.visible ? action : scroll)
    Component.onCompleted: if (!sessionEnded) history.loadDetail(sessionId, pcId)

    function showRelated(filters) {
        if (fromProfile) {
            stackView.replace("qrc:/gui/FogHubHistory.qml", { account: history.account, filters: filters })
            return
        }
        relatedRequested(filters)
        stackView.pop()
    }

    function openRental(reviewEnd) {
        if (!ready || record.status !== 1) return
        openedEndAction = reviewEnd
        stackView.push("qrc:/gui/FogHubRentalTerms.qml", {
            account: history.account, pcId: pcId, pcName: computerName(record),
            expectedSessionId: sessionId, reviewEndOnLoad: reviewEnd
        })
    }
    function openReview() {
        if (!ready || record.status !== 2 || history.detailBusy) return
        openedEndAction = false
        openedRepeatAction = false
        stackView.push("qrc:/gui/FogHubReview.qml", {account: history.account, sessionId: sessionId, pcId: pcId,
                       pcName: computerName(record), gameName: gameName(record)})
    }
    function repeatRental() {
        if (!ready || record.status !== 2 || history.detailBusy || !StackView.view || StackView.view.currentItem !== page) return
        openedEndAction = false
        openedRepeatAction = true
        stackView.push("qrc:/gui/FogHubRentalTerms.qml", {
            account: history.account, pcId: pcId, pcName: computerName(record), previousSessionId: sessionId,
            gameId: record.game_id > 0 ? record.game_id : 0, gameName: record.game_name || ""
        })
    }

    Flickable {
        id: scroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: form.height + page.gutter * 2
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        ScrollBar.vertical: ScrollBar {}
        function reveal(item) {
            if (!item || !item.visible || !page.visible) return
            var y = item.mapToItem(contentItem, 0, 0).y
            if (y < contentY) contentY = Math.max(0, y - 6)
            else if (y + item.height > contentY + height)
                contentY = Math.max(0, Math.min(contentHeight - height, y + item.height + 6 - height))
        }
        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown) {
                var distance = event.key === Qt.Key_PageUp ? -height : height
                contentY = Math.max(0, Math.min(contentHeight - height, contentY + distance))
                event.accepted = true
            }
        }

        ColumnLayout {
            id: form
            y: page.gutter
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(page.bodyWidth, 700)
            spacing: 16
            ColumnLayout {
                Layout.fillWidth: true
                visible: page.ready
                spacing: 5
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        id: headingName
                        Layout.fillWidth: true
                        text: page.ready ? page.computerName(page.record) : ""
                        textFormat: Text.PlainText
                        color: "#FFFFFF"
                        font.pixelSize: page.width < 600 ? 26 : 32
                        font.weight: Font.Bold
                        wrapMode: Text.Wrap
                    }
                    FogHubBookmarkButton {
                        id: bookmark
                        objectName: "historyBookmark"
                        pcName: headingName.text
                        pcId: page.pcId
                        favorites: page.ready ? page.history.account.favorites : null
                        onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                        KeyNavigation.down: resumeRental.visible ? resumeRental : reviewAction.visible ? reviewAction : relatedPc
                        onClicked: {
                            if (!page.ready || page.StackView.status !== StackView.Active) return
                            page.returningFromBookmark = true
                            stackView.push("qrc:/gui/FogHubBookmark.qml", {account: page.history.account, pcId: pcId, pcName: pcName})
                        }
                    }
                }
                Text {
                    Layout.fillWidth: true
                    visible: !!text
                    text: {
                        if (!page.ready) return ""
                        var game = page.gameName(page.record)
                        return game === page.computerName(page.record) ? "" : game
                    }
                    textFormat: Text.PlainText
                    color: "#D6D8DC"
                    font.pixelSize: 18
                    wrapMode: Text.Wrap
                }
                Text {
                    Layout.fillWidth: true
                    text: page.ready ? page.sessionStatus(page.record) : ""
                    textFormat: Text.PlainText
                    color: page.ready && page.record.status === 1 ? "#83EACE" : "#BCBEC5"
                    font.pixelSize: 15
                    wrapMode: Text.Wrap
                }
            }
            Column {
                id: facts
                Layout.fillWidth: true
                visible: page.ready
                Repeater {
                    model: page.ready ? [
                        { label: qsTr("Started"), value: page.record.date_start },
                        { label: qsTr("Ended"), value: page.record.date_end },
                        { label: qsTr("Session cost"), value: page.sessionCost(page.record) }
                    ] : []
                    delegate: Item {
                        width: facts.width
                        visible: !!modelData.value
                        height: dataRow.implicitHeight + 24
                        Accessible.role: Accessible.StaticText
                        Accessible.name: modelData.label + " " + (modelData.value || "")
                        Rectangle { width: parent.width; height: 1; color: "#50545C" }
                        RowLayout {
                            id: dataRow
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 12
                            Text {
                                Layout.maximumWidth: facts.width * 0.43
                                text: modelData.label
                                color: "#BCBEC5"
                                font.pixelSize: 14
                                wrapMode: Text.Wrap
                            }
                            Text {
                                Layout.fillWidth: true
                                text: modelData.value || ""
                                textFormat: Text.PlainText
                                color: "#FFFFFF"
                                font.pixelSize: 16
                                horizontalAlignment: Text.AlignRight
                                wrapMode: Text.Wrap
                            }
                        }
                    }
                }
            }
            GridLayout {
                Layout.fillWidth: true
                visible: page.ready && page.record.status === 2
                enabled: page.ready && !page.history.detailBusy
                columns: width < 500 ? 1 : 2
                columnSpacing: 10
                rowSpacing: 8
                FogHubButton {
                    id: reviewAction
                    objectName: "historyReview"
                    Layout.fillWidth: true
                    text: page.ready && page.record.has_review === true ? qsTr("Edit review") : qsTr("Rate PC")
                    onClicked: page.openReview()
                    onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                    KeyNavigation.right: rentAgain
                    KeyNavigation.down: parent.columns === 1 ? rentAgain : relatedPc
                    KeyNavigation.up: bookmark
                }
                FogHubButton {
                    id: rentAgain
                    objectName: "historyRentAgain"
                    Layout.fillWidth: true
                    text: qsTr("Rent again")
                    accent: true
                    onClicked: page.repeatRental()
                    onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                    KeyNavigation.left: reviewAction
                    KeyNavigation.up: reviewAction
                    KeyNavigation.down: parent.columns === 2 && relatedGame.visible ? relatedGame : relatedPc
                }
            }
            GridLayout {
                Layout.fillWidth: true
                visible: page.ready && page.record.status === 1
                columns: width < 500 ? 1 : 2
                columnSpacing: 10
                rowSpacing: 8
                FogHubButton {
                    id: resumeRental
                    objectName: "historyActiveRental"
                    Layout.fillWidth: true
                    text: qsTr("Return to rental")
                    accent: true
                    onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                    onClicked: page.openRental(false)
                    KeyNavigation.up: bookmark
                    KeyNavigation.right: endRental
                    KeyNavigation.down: parent.columns === 1 ? endRental : relatedPc
                }
                FogHubButton {
                    id: endRental
                    objectName: "historyEndRental"
                    Layout.fillWidth: true
                    text: qsTr("End rental")
                    onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                    onClicked: page.openRental(true)
                    KeyNavigation.left: resumeRental
                    KeyNavigation.up: resumeRental
                    KeyNavigation.down: parent.columns === 2 && relatedGame.visible ? relatedGame : relatedPc
                }
            }
            GridLayout {
                Layout.fillWidth: true
                visible: page.ready
                columns: width < 500 ? 1 : 2
                columnSpacing: 10
                rowSpacing: 8
                FogHubButton {
                    id: relatedPc
                    Layout.fillWidth: true
                    text: qsTr("Sessions on this PC")
                    onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                    onClicked: page.showRelated({ pc_id: page.pcId })
                    KeyNavigation.right: relatedGame.visible ? relatedGame : null
                    KeyNavigation.down: relatedGame.visible ? relatedGame : null
                    Keys.onUpPressed: {
                        if (endRental.visible) (parent.columns === 1 ? endRental : resumeRental).forceActiveFocus(Qt.TabFocusReason)
                        else if (reviewAction.visible) (parent.columns === 1 ? rentAgain : reviewAction).forceActiveFocus(Qt.TabFocusReason)
                        else bookmark.forceActiveFocus(Qt.TabFocusReason)
                    }
                }
                FogHubButton {
                    id: relatedGame
                    Layout.fillWidth: true
                    visible: page.ready && page.record.game_id > 0
                    text: qsTr("Sessions with this game")
                    onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                    onClicked: page.showRelated({ game_id: page.record.game_id })
                    KeyNavigation.left: relatedPc
                    KeyNavigation.up: parent.columns === 2 ? (endRental.visible ? endRental : rentAgain) : relatedPc
                }
            }
            ColumnLayout {
                id: feedback
                Layout.fillWidth: true
                visible: page.sessionEnded || (page.history && (page.history.detailBusy || !!page.history.detailError))
                spacing: 12
                BusyIndicator {
                    visible: !page.sessionEnded && page.history && page.history.detailBusy
                    running: visible
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    Accessible.name: qsTr("Loading session")
                }
                Text {
                    Layout.fillWidth: true
                    text: page.historyError(page.sessionEnded ? "session" : page.history ? page.history.detailError : "")
                    visible: !!text
                    horizontalAlignment: Text.AlignHCenter
                    font.pixelSize: 15
                    color: "#FF958D"
                    wrapMode: Text.Wrap
                }
                FogHubButton {
                    id: action
                    Layout.alignment: Qt.AlignHCenter
                    readonly property bool missing: !!page.history && page.history.detailError === "missing"
                    visible: page.sessionEnded || (page.history && !page.history.detailBusy && !!page.history.detailError)
                    text: page.sessionEnded || (missing && page.fromProfile) ? qsTr("Back to profile") :
                          missing ? qsTr("Back to history") : qsTr("Retry")
                    onClicked: {
                        if (page.sessionEnded && !page.fromProfile) page.profileRequested()
                        else if (page.sessionEnded || missing) stackView.pop()
                        else page.history.loadDetail(page.sessionId, page.pcId)
                    }
                }
            }
        }
    }
}
