import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3
import FogHubHistory 1.0 as Backend

FogHubHistoryPage {
    id: page
    objectName: qsTr("Session history")
    property var account
    rentalAccount: account
    onRentalEnded: if (!sessionEnded) load(requestedPage, !paging && requestedPage === history.currentPage)
    property var filters: ({})
    property int requestedPage: 1
    property var displayedRows: []
    property bool focusRows: true
    property bool paging: false
    readonly property bool loading: history.listBusy
    readonly property bool menuRefreshEnabled: StackView.status === StackView.Active && !sessionEnded && !loading
    readonly property bool sessionEnded: !account || account.state !== "signedIn" || history.listError === "session"
    readonly property bool filtered: !!(filters.status || filters.pc_id || filters.game_id ||
                                        filters.date_start || filters.date_end)
    entryFocus: sessionEnded ? noticeAction : (focusRows && list.count ? list : filterButton)

    Backend.FogHubHistory { id: history; account: page.account }
    Component.onCompleted: if (!sessionEnded) load(1)
    onLoadingChanged: if (!loading) finishLoad()
    onSessionEndedChanged: if (sessionEnded) displayedRows = []

    function load(number, keepPosition) {
        keepListPosition = !!keepPosition
        requestedPage = number
        history.loadPage(number, filters)
        if (!history.listBusy) finishLoad()
    }

    function goToPage(number) {
        paging = true
        load(number)
    }

    function refreshFromMenu() {
        if (menuRefreshEnabled) load(history.currentPage || requestedPage, true)
    }

    function finishLoad() {
        var position = keepListPosition ? rememberPosition(list, displayedRows) : null
        keepListPosition = false
        if (paging) {
            paging = false
            if (page.StackView.status === StackView.Active) Qt.callLater(focusAfterPaging)
        }
        if (sessionEnded || history.listError || history.currentPage < 1) return
        requestedPage = history.currentPage
        var result = []
        var previousDay = ""
        var rows = history.rows
        for (var i = 0; i < rows.length; ++i) {
            var session = rows[i]
            var stamp = operationDate(session.date_start)
            result.push({
                id: session.id, pcId: session.pc_id, pc: computerName(session),
                details: [gameName(session), stamp.time].filter(Boolean).join(" · "),
                status: sessionStatus(session), statusCode: session.status, cost: sessionCost(session),
                heading: stamp.heading === previousDay ? "" : stamp.heading
            })
            previousDay = stamp.heading
        }
        displayedRows = result
        if (!restorePosition(list, result, position)) {
            list.currentIndex = result.length ? 0 : -1
            list.positionViewAtBeginning()
        }
    }

    function focusAfterPaging() {
        if (page.StackView.status !== StackView.Active) return
        var target = noticeAction.visible ? noticeAction : (list.count ? list : filterButton)
        target.forceActiveFocus(Qt.TabFocusReason)
    }

    function applyFilters(values) {
        filters = values
        displayedRows = []
        focusRows = true
        load(1)
    }

    function openFilters() {
        focusRows = false
        var editor = stackView.push("qrc:/gui/FogHubHistoryFilters.qml", { history: history, filters: filters })
        if (editor) editor.applied.connect(page.applyFilters)
    }

    function openSession(index) {
        if (sessionEnded || loading || index < 0 || index >= displayedRows.length) return
        var session = displayedRows[index]
        var previousY = list.contentY
        list.currentIndex = index
        list.forceActiveFocus(Qt.TabFocusReason)
        list.contentY = previousY
        focusRows = true
        var detail = stackView.push("qrc:/gui/FogHubSessionDetail.qml", {
            history: history, sessionId: session.id, pcId: session.pcId
        })
        if (detail) {
            detail.relatedRequested.connect(page.applyFilters)
            detail.profileRequested.connect(page.returnToProfile)
        }
    }

    function returnToProfile() {
        var profile = stackView.get(page.StackView.index - 1)
        if (profile) stackView.pop(profile)
    }

    ColumnLayout {
        anchors.top: parent.top
        anchors.topMargin: page.width < 600 ? 12 : 22
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(page.bodyWidth, 1000)
        spacing: 10
        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            Text {
                Layout.fillWidth: true
                text: !page.sessionEnded && history.totalCount >= 0 ?
                          qsTr("Sessions · %1").arg(history.totalCount) : qsTr("Sessions")
                color: "#FFFFFF"
                font.pixelSize: page.width < 600 ? 23 : 30
                font.weight: Font.Bold
                wrapMode: Text.Wrap
            }
            FogHubButton {
                id: filterButton
                visible: !page.sessionEnded
                text: page.filtered ? qsTr("Filters applied") : qsTr("Filters")
                marked: page.filtered
                leadingIcon: "../res/foghub_filters.svg"
                onClicked: page.openFilters()
                Keys.onDownPressed: {
                    if (noticeAction.visible) noticeAction.forceActiveFocus(Qt.TabFocusReason)
                    else if (list.count) list.forceActiveFocus(Qt.TabFocusReason)
                }
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            visible: page.sessionEnded || !!history.listError || page.loading || !list.count
            spacing: 8
            BusyIndicator {
                visible: page.loading && !page.sessionEnded
                running: visible
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: 32
                Layout.preferredHeight: 32
                Accessible.name: qsTr("Loading sessions")
            }
            Text {
                Layout.fillWidth: true
                Layout.topMargin: 8
                visible: !!text
                text: page.sessionEnded ? page.historyError("session") :
                      history.listError ? page.historyError(history.listError) :
                      page.loading || list.count ? "" :
                      page.filtered ? qsTr("No sessions match these filters.") : qsTr("Your FogHub sessions will appear here.")
                color: page.sessionEnded || history.listError ? "#FF958D" : "#BCBEC5"
                horizontalAlignment: Text.AlignHCenter
                font.pixelSize: 15
                wrapMode: Text.Wrap
            }
            FogHubButton {
                id: noticeAction
                Layout.alignment: Qt.AlignHCenter
                visible: page.sessionEnded || (!page.loading && (!!history.listError || (!list.count && page.filtered)))
                text: page.sessionEnded ? qsTr("Back to profile") : history.listError ? qsTr("Retry") : qsTr("Reset filters")
                onClicked: {
                    if (page.sessionEnded) page.returnToProfile()
                    else if (history.listError) page.goToPage(page.requestedPage)
                    else page.applyFilters({})
                }
                KeyNavigation.up: filterButton
                KeyNavigation.down: list.count ? list : null
            }
        }
        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            model: page.displayedRows
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            activeFocusOnTab: true
            enabled: count > 0 && (!page.loading || page.keepListPosition)
            highlightMoveDuration: 0
            keyNavigationEnabled: false
            ScrollBar.vertical: ScrollBar {}
            Keys.onReturnPressed: page.openSession(currentIndex)
            Keys.onEnterPressed: page.openSession(currentIndex)
            Keys.onSpacePressed: page.openSession(currentIndex)
            Keys.onUpPressed: {
                if (currentIndex > 0) --currentIndex
                else (noticeAction.visible ? noticeAction : filterButton).forceActiveFocus(Qt.TabFocusReason)
            }
            Keys.onDownPressed: {
                if (currentIndex < count - 1) ++currentIndex
                else if (pager.visible && !page.loading)
                    (next.enabled ? next : previous).forceActiveFocus(Qt.TabFocusReason)
            }
            delegate: Column {
                id: line
                width: list.width - (list.contentHeight > list.height ? 10 : 0)
                Text {
                    visible: !!modelData.heading
                    topPadding: 11
                    bottomPadding: 7
                    text: modelData.heading
                    font.pixelSize: 16
                    font.weight: Font.DemiBold
                    color: "#83EACE"
                }
                AbstractButton {
                    id: row
                    width: parent.width
                    height: rowContent.implicitHeight + 20
                    hoverEnabled: true
                    focusPolicy: Qt.NoFocus
                    Accessible.name: [modelData.heading, modelData.pc, modelData.details,
                                       modelData.status, modelData.cost].filter(Boolean).join(", ")
                    onClicked: page.openSession(index)
                    background: Rectangle {
                        radius: 7
                        color: row.hovered || (list.activeFocus && index === list.currentIndex) ? "#282B31" : "transparent"
                        border.color: "#83EACE"
                        border.width: list.activeFocus && index === list.currentIndex ? 2 : 0
                    }
                    RowLayout {
                        id: rowContent
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: page.width < 500 ? 10 : 16
                        Rectangle {
                            Layout.preferredWidth: 36
                            Layout.preferredHeight: 36
                            Layout.alignment: Qt.AlignTop
                            radius: width / 2
                            color: "#34373D"
                            Image {
                                width: 18; height: 18
                                anchors.centerIn: parent
                                source: "../res/desktop_windows-48px.svg"
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 3
                            Text {
                                Layout.fillWidth: true
                                text: modelData.pc
                                textFormat: Text.PlainText
                                font.pixelSize: 17
                                font.weight: Font.DemiBold
                                color: "#FFFFFF"
                                elide: Text.ElideRight
                            }
                            Text {
                                Layout.fillWidth: true
                                visible: !!text
                                text: modelData.details
                                textFormat: Text.PlainText
                                font.pixelSize: 14
                                color: "#BCBEC5"
                                elide: Text.ElideRight
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 5
                                Text {
                                    visible: modelData.statusCode === 2
                                    text: "✓"
                                    font.pixelSize: 13
                                    color: "#BCBEC5"
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: modelData.status
                                    textFormat: Text.PlainText
                                    font.pixelSize: 14
                                    color: modelData.statusCode === 1 ? "#83EACE" : "#BCBEC5"
                                    elide: Text.ElideRight
                                }
                            }
                        }
                        Text {
                            Layout.alignment: Qt.AlignTop
                            Layout.maximumWidth: row.width * 0.4
                            visible: !!text
                            text: modelData.cost
                            color: "#FFFFFF"
                            font.pixelSize: 17
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                    }
                }
                Rectangle { width: parent.width; height: 1; color: "#41454D" }
            }
        }
        RowLayout {
            id: pager
            Layout.fillWidth: true
            Layout.bottomMargin: 10
            visible: !page.sessionEnded && history.pageCount > 1
            spacing: 6
            FogHubButton {
                id: previous
                text: qsTr("Previous")
                enabled: !page.loading && history.currentPage > 1
                opacity: enabled ? 1 : 0.42
                onClicked: page.goToPage(history.currentPage - 1)
                KeyNavigation.up: list
                KeyNavigation.right: next
            }
            Text {
                Layout.fillWidth: true
                text: qsTr("Page %1 of %2").arg(history.currentPage).arg(history.pageCount)
                color: "#BCBEC5"
                font.pixelSize: 14
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
            }
            FogHubButton {
                id: next
                text: qsTr("Next")
                enabled: !page.loading && history.currentPage < history.pageCount
                opacity: enabled ? 1 : 0.42
                onClicked: page.goToPage(history.currentPage + 1)
                KeyNavigation.up: list
                KeyNavigation.left: previous
            }
        }
    }
}
