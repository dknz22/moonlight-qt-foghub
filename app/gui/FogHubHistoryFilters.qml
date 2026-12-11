import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Layouts 1.3

FogHubPage {
    id: page
    property var history
    property var filters: ({})
    property bool choicesRequested: false
    signal applied(var filters)
    objectName: qsTr("Session filters")
    entryFocus: statusField.control

    function setDraft(values) {
        statusField.selectedId = Number(values.status) || 0
        pc.selectedId = Number(values.pc_id) || 0
        game.selectedId = Number(values.game_id) || 0
        from.text = values.date_start || ""
        until.text = values.date_end || ""
        from.errorText = until.errorText = ""
    }

    function submit() {
        var dates = [from, until]
        for (var i = 0; i < dates.length; i++) {
            if (dates[i].text && !dates[i].parsed()) {
                dates[i].errorText = qsTr("Enter a valid date in YYYY-MM-DD format.")
                dates[i].control.forceActiveFocus(Qt.TabFocusReason)
                return
            }
        }
        if (from.text && until.text && from.text > until.text) {
            until.errorText = qsTr("The end date must be on or after the start date.")
            until.control.forceActiveFocus(Qt.TabFocusReason)
            return
        }

        var result = {}
        if (statusField.selectedId) result.status = statusField.selectedId
        if (pc.selectedId) result.pc_id = pc.selectedId
        if (game.selectedId) result.game_id = game.selectedId
        if (from.text) result.date_start = from.text
        if (until.text) result.date_end = until.text
        applied(result)
        stackView.pop()
    }

    function requestChoices() {
        if (history && !history.choicesBusy && (!choicesRequested || history.choicesError)) {
            choicesRequested = true
            history.loadChoices()
        }
    }

    function choiceError(code) {
        switch (code) {
        case "network": return qsTr("Could not load computer and game names. Check your connection.")
        case "session": return qsTr("Your session has expired. Sign in again to load names.")
        case "invalid": return qsTr("FogHub returned an unexpected response while loading names.")
        case "service": return qsTr("FogHub is unavailable. Try loading names again later.")
        default: return ""
        }
    }

    Component.onCompleted: setDraft(filters || {})

    Flickable {
        id: scroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: form.height + 2 * page.gutter
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        ScrollBar.vertical: ScrollBar {}
        function reveal(item) {
            var y = item.mapToItem(contentItem, 0, 0).y
            if (y < contentY) contentY = Math.max(0, y - 6)
            else if (y + item.height > contentY + height)
                contentY = Math.max(0, Math.min(contentHeight - height, y + item.height + 6 - height))
        }

        ColumnLayout {
            id: form
            y: page.gutter
            width: Math.min(page.bodyWidth, 620)
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 14
            FogHubHistoryChoice {
                id: statusField
                Layout.fillWidth: true
                label: qsTr("Status")
                control.objectName: "historyStatus"
                choices: [{id: 1, name: qsTr("Active")}, {id: 2, name: qsTr("Completed")}]
                onFocused: scroll.reveal(this)
            }
            GridLayout {
                Layout.fillWidth: true
                columns: width < 470 ? 1 : 2
                rowSpacing: 12
                columnSpacing: 12
                FogHubHistoryDate {
                    id: from
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.alignment: Qt.AlignTop
                    label: qsTr("Start date")
                    control.objectName: "historyFrom"
                    calendarButton.objectName: "historyFromCalendar"
                    onFocused: scroll.reveal(this)
                }
                FogHubHistoryDate {
                    id: until
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Layout.alignment: Qt.AlignTop
                    label: qsTr("End date")
                    control.objectName: "historyUntil"
                    onFocused: scroll.reveal(this)
                }
            }
            FogHubHistoryChoice {
                id: pc
                Layout.fillWidth: true
                label: qsTr("Computer")
                control.objectName: "historyPc"
                choices: page.history ? page.history.computers : []
                missingName: qsTr("PC #%1")
                onOpened: page.requestChoices()
                onFocused: scroll.reveal(this)
            }
            FogHubHistoryChoice {
                id: game
                Layout.fillWidth: true
                label: qsTr("Game")
                control.objectName: "historyGame"
                choices: page.history ? page.history.games : []
                missingName: qsTr("Game #%1")
                onOpened: page.requestChoices()
                onFocused: scroll.reveal(this)
            }
            Text {
                Layout.fillWidth: true
                visible: text.length > 0
                text: !page.history ? "" : page.history.choicesBusy ? qsTr("Loading computer and game names…")
                                                                    : page.choiceError(page.history.choicesError)
                color: page.history && page.history.choicesBusy ? "#BCBEC5" : "#FF958D"
                font.pixelSize: 14
                wrapMode: Text.Wrap
            }
            FogHubButton {
                id: retry
                objectName: "historyRetry"
                visible: !!page.history && !!page.history.choicesError && !page.history.choicesBusy
                text: qsTr("Retry")
                onClicked: page.requestChoices()
                onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
            }
            GridLayout {
                Layout.fillWidth: true
                columns: width < 390 ? 1 : 3
                columnSpacing: 8
                rowSpacing: 8
                FogHubButton {
                    objectName: "historyApply"
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    text: qsTr("Apply")
                    accent: true
                    onClicked: page.submit()
                    onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                }
                FogHubButton {
                    objectName: "historyReset"
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    text: qsTr("Reset")
                    onClicked: page.setDraft({})
                    onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                }
                FogHubButton {
                    objectName: "historyCancel"
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    text: qsTr("Cancel")
                    onClicked: stackView.pop()
                    onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                }
            }
        }
    }
}
