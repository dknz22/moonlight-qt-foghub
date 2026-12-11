import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3
import FogHubWallet 1.0 as Backend

FogHubHistoryPage {
    id: page
    objectName: qsTr("Balance")
    property var account
    rentalAccount: account
    onRentalEnded: if (!sessionEnded) requestPage(requestedPage, !paging && requestedPage === wallet.currentPage)
    property var selectedPlanId: 0
    property int operationType: 0
    property string operationDateFilter: ""
    property int requestedPage: 1
    property var displayedRows: []
    property var typeNames: ({})
    property bool paging: false
    property bool returnToFilters: false
    readonly property bool loading: wallet.operationsBusy
    readonly property bool menuRefreshEnabled: StackView.status === StackView.Active && !sessionEnded &&
                                               !loading && !account.busy && !filtersDialog.visible
    readonly property bool filtered: !!operationType || !!operationDateFilter
    readonly property bool sessionEnded: !account || account.state !== "signedIn" || wallet.operationsError === "session"
    entryFocus: sessionEnded ? backButton : list.headerItem ?
                    (returnToFilters ? list.headerItem.filterButton : list.headerItem.topUpButton) : list

    Backend.FogHubWallet { id: wallet; account: page.account }
    Component.onCompleted: {
        if (!sessionEnded) {
            account.refresh()
            requestPage(1)
        }
    }
    onLoadingChanged: if (!loading) finishPage()
    onSessionEndedChanged: if (sessionEnded) {
        displayedRows = []
        typeNames = ({})
        selectedPlanId = 0
        if (filtersDialog && filtersDialog.visible) filtersDialog.close()
    }

    function money(amount) {
        return qsTr("%1 ₽").arg((Number(amount) / 100).toLocaleString(Qt.locale(), 'f', amount % 100 ? 2 : 0))
    }
    function typeLabel(kind) {
        return typeNames[kind] || qsTr("Type %1").arg(kind)
    }
    function requestPage(number, keepPosition) {
        keepListPosition = !!keepPosition
        requestedPage = number
        wallet.loadOperations(number, operationType, operationDateFilter)
        if (!wallet.operationsBusy) finishPage()
    }
    function goToPage(number) {
        paging = true
        requestPage(number)
    }
    function refreshFromMenu() {
        if (!menuRefreshEnabled) return
        account.refresh()
        requestPage(wallet.currentPage || requestedPage, true)
    }
    function finishPage() {
        var position = keepListPosition ? rememberPosition(list, displayedRows) : null
        keepListPosition = false
        var moveFocus = paging
        paging = false
        if (sessionEnded) return
        if (!wallet.operationsError && wallet.currentPage >= 1) {
            requestedPage = wallet.currentPage
            var result = []
            var names = { 1: typeNames[1], 2: typeNames[2] }
            var previousDay = ""
            var operations = wallet.operations
            for (var i = 0; i < operations.length; ++i) {
                var op = operations[i]
                var title = (op.type_text || "").trim()
                if (title && (op.type === 1 || op.type === 2)) names[op.type] = title
                title = title || names[op.type] || qsTr("Type %1").arg(op.type)
                var stamp = operationDate(op.date_in)
                var note = (op.description || "").trim()
                var amount = typeof op.value === "number" ? money(op.value) : ""
                result.push({ id: op.id, kind: op.type, title: title, heading: stamp.heading === previousDay ? "" : stamp.heading,
                              time: stamp.time, note: note === title ? "" : note, credit: op.value > 0,
                              amount: (op.value > 0 ? "+" : "") + amount })
                previousDay = stamp.heading
            }
            typeNames = names
            displayedRows = result
            if (!restorePosition(list, result, position)) {
                list.currentIndex = result.length ? 0 : -1
                if (moveFocus && result.length) list.positionViewAtIndex(0, ListView.Beginning)
                else list.positionViewAtBeginning()
            }
        }
        if (moveFocus && page.StackView.status === StackView.Active) Qt.callLater(focusResults)
    }
    function focusResults() {
        if (sessionEnded || page.StackView.status !== StackView.Active || !list.headerItem) return
        var target = wallet.operationsError ? list.headerItem.retryButton :
                     (list.count ? list : list.headerItem.filterButton)
        if (target === list) list.enterRows()
        else {
            list.reveal(target)
            target.forceActiveFocus(Qt.TabFocusReason)
        }
    }
    function openPlans() {
        if (sessionEnded) return
        returnToFilters = false
        var plans = stackView.push("qrc:/gui/FogHubTopUp.qml", { wallet: wallet, selectedPlanId: selectedPlanId })
        if (plans) {
            plans.planSelected.connect(page.rememberPlan)
            plans.checkoutFinished.connect(page.refreshAfterCheckout)
        }
    }
    function rememberPlan(planId) { selectedPlanId = planId }
    function refreshAfterCheckout() {
        if (sessionEnded) return
        operationType = 0
        operationDateFilter = ""
        displayedRows = []
        account.refresh()
        requestPage(1)
    }

    FogHubBalanceFilters {
        id: filtersDialog
        choices: [{ id: 1, name: page.typeLabel(1) }, { id: 2, name: page.typeLabel(2) }]
        onApplied: function(kind, date) {
            if (kind === page.operationType && date === page.operationDateFilter) return
            page.operationType = kind
            page.operationDateFilter = date
            page.displayedRows = []
            opener = null
            page.goToPage(1)
        }
    }

    ColumnLayout {
        anchors.top: parent.top
        anchors.topMargin: page.width < 600 ? 12 : 20
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(page.bodyWidth, 860)
        spacing: 8
        ColumnLayout {
            Layout.fillWidth: true
            visible: page.sessionEnded
            spacing: 10
            Text {
                Layout.fillWidth: true
                text: qsTr("Your sign-in has expired. Sign in again to view your balance.")
                color: "#FF958D"
                font.pixelSize: 15
                wrapMode: Text.Wrap
                horizontalAlignment: Text.AlignHCenter
            }
            FogHubButton {
                id: backButton
                Layout.alignment: Qt.AlignHCenter
                text: qsTr("Back to profile")
                onClicked: stackView.pop()
            }
        }
        ListView {
            id: list
            Layout.fillWidth: true
            Layout.fillHeight: true
            visible: !page.sessionEnded
            model: page.displayedRows
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            activeFocusOnTab: true
            keyNavigationEnabled: false
            highlightMoveDuration: 0
            ScrollBar.vertical: ScrollBar {}
            function reveal(item) {
                if (!item || !item.visible || !page.visible) return
                var y = item.mapToItem(contentItem, 0, 0).y
                if (y < contentY) contentY = y
                else if (y + item.height > contentY + height) contentY = y + item.height - height
            }
            function enterRows() {
                if (!count) return
                if (currentIndex < 0) currentIndex = 0
                positionViewAtIndex(currentIndex, ListView.Contain)
                if (currentItem) currentItem.forceActiveFocus(Qt.TabFocusReason)
            }
            Keys.onUpPressed: {
                if (currentIndex > 0) --currentIndex
                else if (headerItem) headerItem.filterButton.forceActiveFocus(Qt.TabFocusReason)
            }
            Keys.onDownPressed: {
                if (currentIndex < count - 1) ++currentIndex
                else if (pager.visible && !page.loading)
                    (next.enabled ? next : previous).forceActiveFocus(Qt.TabFocusReason)
            }
            header: ColumnLayout {
                id: header
                width: list.width - 8
                spacing: 12
                property alias topUpButton: topUp
                property alias filterButton: filter
                property alias retryButton: retry
                readonly property bool hasControlFocus: topUp.activeFocus || filter.activeFocus ||
                                                        balanceRetry.activeFocus || retry.activeFocus
                Rectangle {
                    id: hero
                    Layout.fillWidth: true
                    Layout.preferredHeight: heroContent.implicitHeight + 32
                    color: "transparent"
                    Image {
                        anchors.fill: parent
                        source: "../res/foghub_profile_balance.svg"
                        fillMode: Image.Stretch
                        sourceSize.width: Math.max(1, Math.round(width))
                        sourceSize.height: Math.max(1, Math.round(height))
                    }
                    GridLayout {
                        id: heroContent
                        x: 18
                        width: parent.width - 36
                        anchors.verticalCenter: parent.verticalCenter
                        columns: width < 440 ? 1 : 2
                        columnSpacing: 12
                        rowSpacing: 10
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            RowLayout {
                                spacing: 7
                                Text {
                                    text: qsTr("Available balance")
                                    color: "#83EACE"
                                    font.pixelSize: 15
                                }
                                BusyIndicator {
                                    Layout.preferredWidth: 18
                                    Layout.preferredHeight: 18
                                    visible: page.account && page.account.busy
                                    running: visible
                                    Accessible.name: qsTr("Refreshing balance")
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                text: !page.account || page.account.error ? qsTr("Unavailable") :
                                                                           page.money(page.account.balanceKopecks)
                                color: "#FFFFFF"
                                font.pixelSize: page.width < 600 ? 32 : 39
                                font.weight: Font.DemiBold
                                wrapMode: Text.Wrap
                            }
                        }
                        FogHubButton {
                            id: topUp
                            accent: true
                            text: qsTr("Top up balance")
                            onClicked: page.openPlans()
                            onActiveFocusChanged: if (activeFocus) list.reveal(this)
                            KeyNavigation.down: balanceRetry.visible ? balanceRetry : filter
                        }
                    }
                }
                Text {
                    Layout.fillWidth: true
                    visible: !!text
                    text: page.account && !page.account.busy ? page.historyError(page.account.error) : ""
                    color: "#FF958D"
                    font.pixelSize: 14
                    wrapMode: Text.Wrap
                }
                FogHubButton {
                    id: balanceRetry
                    visible: page.account && !page.account.busy && !!page.account.error
                    text: qsTr("Refresh balance")
                    onClicked: page.account.refresh()
                    onActiveFocusChanged: if (activeFocus) list.reveal(this)
                    KeyNavigation.up: topUp
                    KeyNavigation.down: filter
                }
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        Layout.fillWidth: true
                        text: qsTr("Transactions")
                        color: "#FFFFFF"
                        font.pixelSize: page.width < 600 ? 22 : 27
                        font.weight: Font.Bold
                        wrapMode: Text.Wrap
                    }
                    FogHubButton {
                        id: filter
                        text: qsTr("Filters")
                        marked: page.filtered
                        leadingIcon: "../res/foghub_filters.svg"
                        onActiveFocusChanged: if (activeFocus) list.reveal(this)
                        onClicked: {
                            page.returnToFilters = true
                            filtersDialog.edit(page.operationType, page.operationDateFilter, filter)
                        }
                        KeyNavigation.up: balanceRetry.visible ? balanceRetry : topUp
                        Keys.onDownPressed: {
                            if (retry.visible) retry.forceActiveFocus(Qt.TabFocusReason)
                            else list.enterRows()
                        }
                    }
                }
                Text {
                    Layout.fillWidth: true
                    visible: page.filtered
                    text: [page.operationType ? page.typeLabel(page.operationType) : "",
                           page.operationDateFilter ? page.operationDate(page.operationDateFilter).heading : ""].filter(Boolean).join(" · ")
                    textFormat: Text.PlainText
                    color: "#83EACE"
                    font.pixelSize: 14
                    wrapMode: Text.Wrap
                }
                BusyIndicator {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    visible: page.loading
                    running: visible
                    Accessible.name: qsTr("Loading transactions")
                }
                Text {
                    Layout.fillWidth: true
                    visible: !!text
                    text: wallet.operationsError ? page.historyError(wallet.operationsError) :
                          page.loading || list.count ? "" : qsTr("No transactions.")
                    color: wallet.operationsError ? "#FF958D" : "#BCBEC5"
                    font.pixelSize: 15
                    wrapMode: Text.Wrap
                    horizontalAlignment: Text.AlignHCenter
                }
                FogHubButton {
                    id: retry
                    Layout.alignment: Qt.AlignHCenter
                    visible: !page.loading && !!wallet.operationsError
                    text: qsTr("Retry")
                    onClicked: page.goToPage(page.requestedPage)
                    onActiveFocusChanged: if (activeFocus) list.reveal(this)
                    KeyNavigation.up: filter
                    Keys.onDownPressed: list.enterRows()
                }
            }
            delegate: Column {
                id: line
                width: list.width - 8
                Text {
                    visible: !!modelData.heading
                    topPadding: 12
                    bottomPadding: 5
                    text: modelData.heading
                    color: "#BCBEC5"
                    font.pixelSize: 15
                }
                Rectangle {
                    width: parent.width
                    height: Math.max(48, rowContent.implicitHeight) + 16
                    radius: 7
                    readonly property bool highlighted: list.activeFocus && list.headerItem &&
                                                        !list.headerItem.hasControlFocus && list.currentIndex === index
                    color: highlighted ? "#282B31" : "transparent"
                    border.width: highlighted ? 2 : 0
                    border.color: "#83EACE"
                    Accessible.role: Accessible.ListItem
                    Accessible.name: [modelData.heading, modelData.title, modelData.amount,
                                       modelData.time, modelData.note].filter(Boolean).join(", ")
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            var y = list.contentY
                            list.currentIndex = index
                            line.forceActiveFocus(Qt.MouseFocusReason)
                            list.contentY = y
                        }
                    }
                    RowLayout {
                        id: rowContent
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: 6
                        anchors.rightMargin: 6
                        spacing: 10
                        Image {
                            Layout.preferredWidth: 34
                            Layout.preferredHeight: 34
                            Layout.alignment: Qt.AlignTop
                            source: modelData.kind === 1 ? "../res/foghub_wallet_credit.svg" :
                                    modelData.kind === 2 ? "../res/foghub_wallet_session.svg" : ""
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 3
                            Text {
                                Layout.fillWidth: true
                                text: modelData.title
                                textFormat: Text.PlainText
                                color: "#FFFFFF"
                                font.pixelSize: 16
                                font.weight: Font.DemiBold
                                wrapMode: Text.Wrap
                            }
                            Text {
                                Layout.fillWidth: true
                                visible: !!text
                                text: modelData.time
                                textFormat: Text.PlainText
                                color: "#BCBEC5"
                                font.pixelSize: 14
                                wrapMode: Text.Wrap
                            }
                            Text {
                                Layout.fillWidth: true
                                visible: !!text
                                text: modelData.note
                                textFormat: Text.PlainText
                                color: "#BCBEC5"
                                font.pixelSize: 14
                                wrapMode: Text.Wrap
                            }
                        }
                        Text {
                            Layout.alignment: Qt.AlignTop
                            Layout.maximumWidth: rowContent.width * 0.4
                            text: modelData.amount
                            color: modelData.credit ? "#83EACE" : "#FFFFFF"
                            font.pixelSize: 17
                            font.weight: Font.DemiBold
                            wrapMode: Text.Wrap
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
            visible: !page.sessionEnded && wallet.pageCount > 1
            FogHubButton {
                id: previous
                text: qsTr("Previous")
                enabled: !page.loading && wallet.currentPage > 1
                opacity: enabled ? 1 : 0.42
                onClicked: page.goToPage(wallet.currentPage - 1)
                KeyNavigation.up: list
                KeyNavigation.right: next
            }
            Text {
                Layout.fillWidth: true
                text: qsTr("Page %1 of %2").arg(wallet.currentPage).arg(wallet.pageCount)
                color: "#BCBEC5"
                font.pixelSize: 14
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
            }
            FogHubButton {
                id: next
                text: qsTr("Next")
                enabled: !page.loading && wallet.currentPage < wallet.pageCount
                opacity: enabled ? 1 : 0.42
                onClicked: page.goToPage(wallet.currentPage + 1)
                KeyNavigation.up: list
                KeyNavigation.left: previous
            }
        }
    }
}
