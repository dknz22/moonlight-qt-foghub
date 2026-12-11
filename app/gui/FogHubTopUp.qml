import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3
import QtQuick.Templates 2.2 as T
import QtQuick.Window 2.2

FogHubPage {
    id: page
    objectName: qsTr("Top up")
    property var wallet
    property bool returnToTerms: false
    property var selectedPlanId: 0
    signal planSelected(var planId)
    signal checkoutFinished()

    property bool initialized: false
    property bool ownsCheckout: false
    property var checkoutOwner
    property bool autoOpenArmed: false
    property real submittedPrice: 0
    property bool browserOpened: false
    property bool openFailed: false
    property string rejectedEmail: ""
    property bool emailRejected: false
    readonly property var currentOwner: wallet ? wallet.account : null
    readonly property string checkoutState: wallet && wallet.checkoutState ? wallet.checkoutState : "idle"
    readonly property bool creating: ownsCheckout && checkoutState === "creating"
    readonly property bool showCheckout: ownsCheckout && !sessionEnded &&
                                         (checkoutState === "ready" || checkoutState === "uncertain")
    readonly property bool sessionEnded: !wallet || !wallet.account || wallet.account.state !== "signedIn" ||
                                         wallet.plansError === "session" || checkoutState === "session"
    readonly property bool loading: !sessionEnded && wallet.plansBusy
    readonly property bool menuRefreshEnabled: StackView.status === StackView.Active && initialized && !sessionEnded &&
                                               !loading && checkoutState !== "creating" &&
                                               checkoutState !== "ready" && checkoutState !== "uncertain"
    function refreshFromMenu() {
        if (menuRefreshEnabled) wallet.loadPlans()
    }
    readonly property bool ready: initialized && !sessionEnded && !loading && !wallet.plansError
    readonly property var plans: ready ? wallet.plans : []
    readonly property int selectedIndex: {
        for (var i = 0; i < plans.length; i++)
            if (plans[i].id === selectedPlanId) return i
        return -1
    }
    readonly property var selectedPlan: selectedIndex >= 0 ? plans[selectedIndex] : null
    readonly property string emailError: {
        if (!email) return ""
        var address = email.text.trim()
        if (emailRejected && address === rejectedEmail)
            return address ? qsTr("FogHub could not accept this email address.") : qsTr("FogHub requires an email for this receipt.")
        if (!address) return ""
        return /^[^\s@]+@[^\s@.]+(?:\.[^\s@.]+)+$/.test(address) ? "" : qsTr("Enter a valid email address.")
    }
    entryFocus: showCheckout ? checkout.entryFocus : tiles.count ? (tiles.itemAt(Math.max(0, selectedIndex)) || scroll) :
                retry.visible ? retry : scroll

    Component.onCompleted: {
        if (!sessionEnded) wallet.loadPlans()
        initialized = true
    }
    onPlansChanged: Qt.callLater(reconcileSelection)
    onReadyChanged: Qt.callLater(reconcileSelection)
    onCheckoutStateChanged: if (ownsCheckout) Qt.callLater(handleCheckoutState)
    onCurrentOwnerChanged: if (ownsCheckout && currentOwner !== checkoutOwner) releaseCheckout(false)
    onSessionEndedChanged: if (sessionEnded && initialized) {
        releaseCheckout(false)
        email.clear()
    }
    StackView.onDeactivating: {
        autoOpenArmed = false
        // A covered screen stays on the stack and keeps its invoice for manual opening.
        var view = page.StackView.view
        var index = page.StackView.index
        if (!view || index < 0 || index >= view.depth || view.get(index) !== page)
            releaseCheckout(true)
    }
    StackView.onRemoved: releaseCheckout(true)
    Component.onDestruction: releaseCheckout(false)

    function foreground() {
        var view = page.StackView.view
        var window = page.Window.window
        return page.visible && view && view.currentItem === page && page.StackView.status === StackView.Active &&
                window && window.visible && window.active
    }

    function submitCheckout() {
        if (!foreground() || !selectedPlan || !ready || creating || showCheckout) return
        if (emailError) {
            email.forceActiveFocus(Qt.TabFocusReason)
            return
        }
        checkoutOwner = currentOwner
        ownsCheckout = true
        submittedPrice = Number(selectedPlan.price)
        autoOpenArmed = true
        openFailed = browserOpened = emailRejected = false
        wallet.createCheckout(selectedPlanId, email.text.trim())
        // A native validation failure can be reported synchronously.
        Qt.callLater(handleCheckoutState)
    }

    function handleCheckoutState() {
        if (!ownsCheckout || sessionEnded || checkoutOwner !== currentOwner) return
        if (checkoutState === "creating" || checkoutState === "idle") return
        var canAutoOpen = autoOpenArmed
        autoOpenArmed = false
        if (checkoutState === "ready") {
            email.clear()
            if (canAutoOpen && foreground() && wallet.checkoutAmount === submittedPrice) openProvider()
        } else if (checkoutState === "uncertain") {
            email.clear()
        } else if (checkoutState === "invalidEmail") {
            rejectedEmail = email.text.trim()
            emailRejected = true
            if (foreground()) email.forceActiveFocus(Qt.TabFocusReason)
        } else if (checkoutState === "planGone") {
            releaseCheckout(false)
            choose(-1)
            wallet.loadPlans()
        }
    }

    function openProvider() {
        if (!currentInvoice()) return
        autoOpenArmed = false
        var opened = wallet.openCheckout()
        openFailed = !opened
        if (opened) browserOpened = true
    }

    function currentInvoice() {
        return foreground() && ownsCheckout && !sessionEnded && currentOwner === checkoutOwner && checkoutState === "ready"
    }

    function releaseCheckout(refresh) {
        if (!ownsCheckout) return
        var sameOwner = wallet && checkoutOwner === currentOwner
        var needsRefresh = sameOwner && !sessionEnded &&
                           (checkoutState === "creating" || checkoutState === "ready" || checkoutState === "uncertain")
        autoOpenArmed = ownsCheckout = false
        checkoutOwner = null
        if (sameOwner) wallet.clearCheckout()
        if (refresh && needsRefresh) checkoutFinished()
    }

    function choose(id) {
        if (creating || showCheckout || selectedPlanId === id) return
        selectedPlanId = id
        planSelected(id)
    }

    function reconcileSelection() {
        if (!ready) return
        if (selectedPlanId === 0 && plans.length) choose(plans[0].id)
        else if (selectedPlanId > 0 && selectedIndex < 0) choose(-1)
    }

    function money(value) {
        return qsTr("%1 ₽").arg(Number(value).toLocaleString(Qt.locale(), 'f', value % 1 ? 2 : 0))
    }

    // Some plan labels repeat the price and bonus that the tiles already show.
    readonly property var priceCaption: {
        var amount = "(?:RUB\\s*)?\\d[\\d\\s.,]*\\s*(?:₽|руб(?:\\.|лей|ля|ль)?|rub(?:les?)?)?"
        return new RegExp("^(?:(?:пополнить баланс на|пополнение(?: баланса)?|top[ -]?up(?: balance)?)\\s+)?" +
                          amount + "(?:\\s*[,·+]?\\s*(?:бонус|bonus)\\s*:?\\s*" + amount + ")?$", "i")
    }

    function details(plan) {
        if (!plan) return ""
        var labels = [plan.description, plan.title, plan.name]
        var generic = ["игрок-" + plan.price, "тариф " + plan.price, "plan " + plan.price]
        for (var i = 0; i < labels.length; i++) {
            var label = typeof labels[i] === "string" ? labels[i].trim() : ""
            if (label && !priceCaption.test(label) && generic.indexOf(label.toLowerCase()) < 0)
                return label
        }
        return ""
    }

    function feedbackMessage() {
        if (sessionEnded) return qsTr("Sign in again to view top-up amounts.")
        if (loading) return qsTr("Loading top-up amounts…")
        switch (wallet.plansError) {
        case "forbidden": return accessDeniedMessage
        case "network": return qsTr("Couldn’t reach FogHub. Check your connection and try again.")
        case "invalid": return qsTr("FogHub returned an unexpected response. Try again later.")
        case "service": return qsTr("FogHub is unavailable. Try again later.")
        }
        return ready && !plans.length ? qsTr("No top-up amounts are available.") : ""
    }

    FontMetrics { id: priceMetrics; font.pixelSize: 20; font.weight: Font.DemiBold }
    FontMetrics { id: bonusMetrics; font.pixelSize: 14; font.weight: Font.DemiBold }

    ColumnLayout {
        anchors.fill: parent
        visible: !page.showCheckout
        spacing: 0
        Flickable {
            id: scroll
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: form.height + 2 * page.gutter
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            ScrollBar.vertical: ScrollBar {}
            Keys.onPressed: function(event) {
                if (event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown) {
                    var step = (event.key === Qt.Key_PageUp ? -1 : 1) * height * 0.9
                    contentY = Math.max(0, Math.min(contentHeight - height, contentY + step))
                    event.accepted = true
                }
            }
            function reveal(item) {
                var y = item.mapToItem(contentItem, 0, 0).y
                if (y < contentY) contentY = Math.max(0, y - 4)
                else if (y + item.height > contentY + height)
                    contentY = Math.max(0, Math.min(contentHeight - height, y + item.height + 4 - height))
            }

            ColumnLayout {
                id: form
                y: page.gutter
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(page.bodyWidth, 700)
                spacing: 14
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: summary.implicitHeight + 32
                    visible: !!page.selectedPlan
                    Image {
                        anchors.fill: parent
                        source: "../res/foghub_profile_balance.svg"
                        fillMode: Image.Stretch
                        sourceSize.width: Math.max(1, Math.round(width))
                        sourceSize.height: Math.max(1, Math.round(height))
                    }
                    Column {
                        id: summary
                        x: 18
                        width: parent.width - 36
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 3
                        Text {
                            width: parent.width
                            text: qsTr("Amount to be credited")
                            color: "#83EACE"
                            font.pixelSize: 16
                            wrapMode: Text.Wrap
                        }
                        Text {
                            objectName: "topUpCredit"
                            width: parent.width
                            text: page.selectedPlan ? page.money(Number(page.selectedPlan.price) + Number(page.selectedPlan.bonus)) : ""
                            color: "#FFFFFF"
                            font.pixelSize: page.width < 600 ? 31 : 37
                            font.weight: Font.Bold
                            fontSizeMode: Text.HorizontalFit
                            minimumPixelSize: 15
                        }
                    }
                }
                BusyIndicator {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredHeight: 36
                    Layout.preferredWidth: 36
                    visible: page.loading
                    running: visible
                }
                Text {
                    objectName: "topUpFeedback"
                    Layout.fillWidth: true
                    visible: !!text
                    text: page.feedbackMessage()
                    color: page.sessionEnded || (page.wallet && page.wallet.plansError) ? "#FF958D" : "#BCBEC5"
                    wrapMode: Text.Wrap
                    font.pixelSize: 16
                }
                FogHubButton {
                    id: retry
                    objectName: "topUpRetry"
                    text: qsTr("Retry")
                    visible: !page.sessionEnded && !page.loading && !!page.wallet.plansError
                    onClicked: page.wallet.loadPlans()
                }
                Text {
                    objectName: "topUpChanged"
                    Layout.fillWidth: true
                    visible: page.ready && page.selectedPlanId === -1
                    text: page.plans.length ? qsTr("Your previous amount is no longer available. Choose another amount.")
                                            : qsTr("Your previous amount is no longer available.")
                    color: "#F8BF55"
                    wrapMode: Text.Wrap
                    font.pixelSize: 15
                }
                Text {
                    Layout.fillWidth: true
                    visible: page.plans.length > 0
                    text: qsTr("Choose an amount")
                    color: "#FFFFFF"
                    font.pixelSize: page.width < 600 ? 21 : 25
                    font.weight: Font.DemiBold
                    wrapMode: Text.Wrap
                }
                Grid {
                    id: grid
                    objectName: "topUpGrid"
                    Layout.fillWidth: true
                    visible: tiles.count > 0
                    enabled: !page.creating
                    spacing: 8
                    readonly property real minTileWidth: {
                        var needed = 90
                        for (var i = 0; i < page.plans.length; i++) {
                            var plan = page.plans[i]
                            needed = Math.max(needed, priceMetrics.advanceWidth(page.money(plan.price)) + 24)
                            if (plan.bonus > 0)
                                needed = Math.max(needed, bonusMetrics.advanceWidth(qsTr("Bonus %1").arg(page.money(plan.bonus))) + 20)
                        }
                        return Math.ceil(needed)
                    }
                    columns: Math.max(1, Math.min(3, Math.floor((width + spacing) / (minTileWidth + spacing))))
                    Repeater {
                        id: tiles
                        model: page.plans
                        delegate: AbstractButton {
                            id: tile
                            objectName: "topUpPlan" + modelData.id
                            readonly property bool chosen: page.selectedPlanId === modelData.id
                            width: (grid.width - grid.spacing * (grid.columns - 1)) / grid.columns
                            height: 74
                            hoverEnabled: true
                            activeFocusOnTab: true
                            Accessible.role: Accessible.RadioButton
                            Accessible.checkable: true
                            Accessible.checked: chosen
                            Accessible.name: price.text + (bonus.visible ? ", " + bonus.text : "")
                            onClicked: page.choose(modelData.id)
                            onActiveFocusChanged: if (activeFocus) scroll.reveal(tile)
                            Keys.onReturnPressed: clicked()
                            Keys.onEnterPressed: clicked()
                            KeyNavigation.left: index % grid.columns ? tiles.itemAt(index - 1) : null
                            KeyNavigation.right: (index + 1) % grid.columns ? tiles.itemAt(index + 1) : null
                            KeyNavigation.up: tiles.itemAt(index - grid.columns)
                            KeyNavigation.down: tiles.itemAt(index + grid.columns) || email
                            background: Rectangle {
                                radius: 9
                                color: tile.chosen ? "#10393F" : tile.hovered ? "#393D45" : "#282B31"
                                border.width: tile.activeFocus || tile.chosen ? 2 : 0
                                border.color: tile.activeFocus ? "#FFFFFF" : "#83EACE"
                            }
                            contentItem: Item {
                                Image {
                                    anchors.right: parent.right
                                    anchors.rightMargin: 5
                                    anchors.top: parent.top
                                    anchors.topMargin: 4
                                    width: 15
                                    height: 15
                                    visible: tile.chosen
                                    source: "../res/foghub_plan_check.svg"
                                }
                                Column {
                                    anchors.centerIn: parent
                                    width: parent.width - 12
                                    spacing: 1
                                    Text {
                                        id: price
                                        width: parent.width
                                        text: page.money(modelData.price)
                                        font: priceMetrics.font
                                        fontSizeMode: Text.HorizontalFit
                                        minimumPixelSize: 12
                                        horizontalAlignment: Text.AlignHCenter
                                        color: "#FFFFFF"
                                    }
                                    Text {
                                        id: bonus
                                        width: parent.width
                                        visible: modelData.bonus > 0
                                        text: qsTr("Bonus %1").arg(page.money(modelData.bonus))
                                        font: bonusMetrics.font
                                        fontSizeMode: Text.HorizontalFit
                                        minimumPixelSize: 11
                                        horizontalAlignment: Text.AlignHCenter
                                        color: "#83EACE"
                                    }
                                }
                            }
                        }
                    }
                }
                Text {
                    objectName: "topUpDescription"
                    Layout.fillWidth: true
                    visible: !!text
                    text: page.details(page.selectedPlan)
                    textFormat: Text.PlainText
                    color: "#BCBEC5"
                    font.pixelSize: 15
                    wrapMode: Text.Wrap
                }
                ColumnLayout {
                    id: receipt
                    Layout.fillWidth: true
                    visible: !!page.selectedPlan
                    spacing: 5
                    Text {
                        Layout.fillWidth: true
                        text: qsTr("Email for receipt (optional)")
                        font.pixelSize: 14
                        color: "#BCBEC5"
                        wrapMode: Text.Wrap
                    }
                    T.TextField {
                        id: email
                        objectName: "checkoutEmail"
                        Layout.fillWidth: true
                        Layout.preferredHeight: 44
                        leftPadding: 12
                        rightPadding: 12
                        topPadding: 0
                        bottomPadding: 0
                        verticalAlignment: TextInput.AlignVCenter
                        font.pixelSize: 16
                        color: "#FFFFFF"
                        selectionColor: "#367564"
                        selectedTextColor: "#FFFFFF"
                        selectByMouse: true
                        maximumLength: 254
                        placeholderText: "email@example.com"
                        readOnly: page.creating
                        inputMethodHints: Qt.ImhEmailCharactersOnly | Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                        Accessible.name: qsTr("Email for receipt (optional)")
                        Accessible.description: page.emailError
                        onActiveFocusChanged: if (activeFocus) scroll.reveal(receipt)
                        onAccepted: if (!page.emailError && submit.enabled) submit.forceActiveFocus(Qt.TabFocusReason)
                        KeyNavigation.priority: KeyNavigation.BeforeItem
                        KeyNavigation.up: tiles.itemAt(Math.max(0, page.selectedIndex))
                        KeyNavigation.down: submit
                        background: Rectangle {
                            radius: 8
                            color: "#282B31"
                            border.width: email.activeFocus ? 2 : 1
                            border.color: page.emailError ? "#FF958D" : email.activeFocus ? "#83EACE" : "#50545C"
                            Text {
                                anchors.fill: parent
                                anchors.leftMargin: email.leftPadding
                                anchors.rightMargin: email.rightPadding
                                visible: !email.length && !email.preeditText.length
                                text: email.placeholderText
                                color: "#9FA2AB"
                                font: email.font
                                verticalAlignment: Text.AlignVCenter
                                elide: Text.ElideRight
                            }
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: !!text
                        text: page.emailError
                        color: "#FF958D"
                        font.pixelSize: 14
                        wrapMode: Text.Wrap
                    }
                    Text {
                        Layout.fillWidth: true
                        text: qsTr("Choose your payment method on the provider’s page in your browser.")
                        color: "#BCBEC5"
                        font.pixelSize: 14
                        wrapMode: Text.Wrap
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: page.ownsCheckout && page.checkoutState === "rejected"
                        text: qsTr("FogHub declined the request. Check the selected amount and receipt email.")
                        color: "#FF958D"
                        font.pixelSize: 14
                        wrapMode: Text.Wrap
                    }
                }
            }
        }

        ColumnLayout {
            Layout.alignment: Qt.AlignHCenter
            Layout.fillWidth: true
            Layout.maximumWidth: Math.min(page.bodyWidth, 700)
            Layout.bottomMargin: page.gutter
            visible: !!page.selectedPlan
            spacing: 10
            Rectangle { Layout.fillWidth: true; height: 1; color: "#50545C" }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Amount to pay")
                    color: "#FFFFFF"
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                    wrapMode: Text.Wrap
                }
                Text {
                    objectName: "topUpPrice"
                    text: page.selectedPlan ? page.money(page.selectedPlan.price) : ""
                    color: "#FFFFFF"
                    font.pixelSize: 22
                    font.weight: Font.DemiBold
                }
            }
            FogHubButton {
                id: submit
                objectName: "checkoutContinue"
                Layout.fillWidth: true
                Layout.preferredHeight: 46
                text: page.creating ? qsTr("Creating invoice…") : qsTr("Choose payment method")
                accent: true
                enabled: page.ready && !!page.selectedPlan && !page.creating && !page.emailError
                opacity: enabled ? 1 : 0.6
                onClicked: page.submitCheckout()
                KeyNavigation.up: email
            }
        }
    }
    FogHubCheckout {
        id: checkout
        anchors.fill: parent
        visible: page.showCheckout
        returnToTerms: page.returnToTerms
        bodyWidth: Math.min(page.bodyWidth, 700)
        gutter: page.gutter
        uncertain: page.checkoutState === "uncertain"
        provider: page.wallet ? page.wallet.checkoutProvider || "" : ""
        amount: page.wallet && page.checkoutState === "ready" ? page.money(page.wallet.checkoutAmount) : ""
        selectedAmount: page.money(page.submittedPrice)
        differentPrice: page.wallet && page.checkoutState === "ready" && page.submittedPrice !== page.wallet.checkoutAmount
        openedInBrowser: page.browserOpened
        openFailed: page.openFailed
        fallbackLink: page.showCheckout && page.checkoutState === "ready" && page.checkoutOwner === page.currentOwner ?
                          page.wallet.checkoutFallbackLink || "" : ""
        qrImage: fallbackLink ? page.wallet.checkoutQrImage || "" : ""
        onOpenRequested: page.openProvider()
        onFallbackRequested: if (page.currentInvoice()) page.wallet.revealCheckoutFallback()
        onCopyRequested: if (page.currentInvoice())
            copyStatus = page.wallet.copyCheckoutLink() ? "copied" : "failed"
        onBalanceRequested: stackView.pop()
    }
}
