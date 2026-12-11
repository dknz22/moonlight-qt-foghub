import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3

FocusScope {
    id: panel
    property real bodyWidth
    property int gutter
    property string provider
    property string amount
    property string selectedAmount
    property bool differentPrice
    property bool uncertain
    property bool openedInBrowser
    property bool openFailed
    property string fallbackLink: ""
    property string qrImage: ""
    property string copyStatus: ""
    readonly property bool hasFallback: !uncertain && fallbackLink.length > 0
    property bool returnToTerms
    readonly property Item entryFocus: hasFallback ? copyLink : uncertain || openedInBrowser ? balance : open
    signal openRequested()
    signal fallbackRequested()
    signal copyRequested()
    signal balanceRequested()
    onFallbackLinkChanged: copyStatus = ""
    onHasFallbackChanged: if (hasFallback && visible && activeFocus) Qt.callLater(function() {
        if (hasFallback && visible && activeFocus) copyLink.forceActiveFocus(Qt.TabFocusReason)
    })

    Flickable {
        id: scroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: form.height + 2 * panel.gutter
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        ScrollBar.vertical: ScrollBar {}
        function reveal(item) {
            var y = item.mapToItem(contentItem, 0, 0).y
            if (y < contentY) contentY = Math.max(0, y - 6)
            else if (y + item.height > contentY + height)
                contentY = Math.min(contentHeight - height, y + item.height + 6 - height)
        }
        Keys.onPressed: function(event) {
            if (event.key === Qt.Key_PageUp || event.key === Qt.Key_PageDown) {
                var step = event.key === Qt.Key_PageUp ? -height : height
                contentY = Math.max(0, Math.min(contentHeight - height, contentY + step))
                event.accepted = true
            }
        }
        ColumnLayout {
            id: form
            y: panel.gutter
            width: panel.bodyWidth
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 16
            Text {
                Layout.fillWidth: true
                text: panel.uncertain ? qsTr("Invoice status unknown") : qsTr("Payment")
                color: "#FFFFFF"
                font.pixelSize: panel.width < 600 ? 26 : 32
                font.weight: Font.Bold
                wrapMode: Text.Wrap
            }
            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: summary.implicitHeight + 32
                visible: !panel.uncertain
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
                        text: qsTr("Invoice amount")
                        color: "#83EACE"
                        font.pixelSize: 15
                        wrapMode: Text.Wrap
                    }
                    Text {
                        width: parent.width
                        text: panel.amount
                        color: "#FFFFFF"
                        font.pixelSize: panel.width < 600 ? 31 : 37
                        font.weight: Font.Bold
                        fontSizeMode: Text.HorizontalFit
                        minimumPixelSize: 15
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                visible: !panel.uncertain && !!panel.provider
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Payment provider")
                    color: "#BCBEC5"
                    font.pixelSize: 15
                    wrapMode: Text.Wrap
                }
                Text {
                    text: panel.provider === "yookassa" ? qsTr("YooKassa") :
                          panel.provider === "robokassa" ? qsTr("Robokassa") : ""
                    color: "#FFFFFF"
                    font.pixelSize: 16
                    font.weight: Font.DemiBold
                }
            }
            Text {
                Layout.fillWidth: true
                visible: !!text
                text: panel.uncertain ? qsTr("FogHub could not confirm whether the invoice was created. Check your balance and transactions before starting another payment.") :
                      panel.differentPrice && !panel.openedInBrowser && !panel.openFailed && !panel.hasFallback ?
                          qsTr("You selected %1. FogHub issued an invoice for %2. Open the payment page to continue with this amount.").arg(panel.selectedAmount).arg(panel.amount) : ""
                color: "#F8BF55"
                font.pixelSize: 15
                wrapMode: Text.Wrap
            }
            Text {
                Layout.fillWidth: true
                visible: !panel.uncertain && !!text
                text: panel.openFailed ? qsTr("Couldn’t open the payment page in your browser.") :
                      panel.hasFallback ? "" :
                      panel.openedInBrowser ? (panel.returnToTerms ?
                          qsTr("After paying in your browser, return to the rental terms to check your balance.") :
                          qsTr("After paying in your browser, refresh your balance to check the transaction.")) :
                                             qsTr("Choose your payment method on the provider’s page in your browser.")
                color: panel.openFailed ? "#FF958D" : "#BCBEC5"
                font.pixelSize: 15
                wrapMode: Text.Wrap
            }
            Text {
                Layout.fillWidth: true
                visible: panel.hasFallback
                text: qsTr("Payment link")
                color: "#FFFFFF"
                font.pixelSize: 18
                font.weight: Font.DemiBold
            }
            Text {
                objectName: "checkoutFallbackLink"
                Layout.fillWidth: true
                visible: panel.hasFallback
                text: panel.fallbackLink
                textFormat: Text.PlainText
                color: "#BCBEC5"
                font.pixelSize: 14
                maximumLineCount: 3
                elide: Text.ElideRight
                wrapMode: Text.WrapAnywhere
            }
            FogHubButton {
                id: copyLink
                objectName: "checkoutCopy"
                Layout.fillWidth: true
                visible: panel.hasFallback
                accent: true
                text: panel.copyStatus === "copied" ? qsTr("Payment link copied") : qsTr("Copy payment link")
                onClicked: panel.copyRequested()
                onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                KeyNavigation.down: open
            }
            Text {
                Layout.fillWidth: true
                visible: panel.hasFallback && panel.copyStatus === "failed"
                text: qsTr("Couldn’t copy the payment link.")
                color: "#FF958D"
                wrapMode: Text.Wrap
            }
            Text {
                Layout.fillWidth: true
                visible: panel.hasFallback
                text: panel.qrImage ? qsTr("Scan to open this invoice on another device.") :
                                      qsTr("A QR code is unavailable for this link.")
                color: "#BCBEC5"
                font.pixelSize: 15
                wrapMode: Text.Wrap
            }
            Image {
                id: qr
                objectName: "checkoutQr"
                readonly property real availableSize: Math.min(form.width, 272)
                readonly property real moduleScale: implicitWidth > 0 ? Math.floor(availableSize / implicitWidth) : 0
                Layout.preferredWidth: moduleScale > 0 ? moduleScale * implicitWidth : availableSize
                Layout.preferredHeight: Layout.preferredWidth
                Layout.alignment: Qt.AlignHCenter
                visible: panel.hasFallback && !!panel.qrImage
                source: visible && panel.qrImage.indexOf("data:image/png;base64,") === 0 ? panel.qrImage : ""
                smooth: false
                cache: false
                fillMode: Image.PreserveAspectFit
                Accessible.role: Accessible.Graphic
                Accessible.name: qsTr("Payment QR code")
            }
            FogHubButton {
                id: open
                objectName: "checkoutOpen"
                Layout.fillWidth: true
                Layout.preferredHeight: 46
                visible: !panel.uncertain
                accent: !panel.openedInBrowser && !panel.hasFallback
                text: panel.openedInBrowser || panel.openFailed ? qsTr("Open payment page again") : qsTr("Open payment page")
                onClicked: panel.openRequested()
                onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                KeyNavigation.up: copyLink.visible ? copyLink : null
                KeyNavigation.down: help.visible ? help : balance
            }
            FogHubButton {
                id: help
                objectName: "checkoutFallback"
                Layout.fillWidth: true
                visible: panel.openedInBrowser && !panel.uncertain && !panel.hasFallback
                text: qsTr("Browser didn’t open?")
                onClicked: panel.fallbackRequested()
                onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                KeyNavigation.up: open
                KeyNavigation.down: balance
            }
            FogHubButton {
                id: balance
                objectName: "checkoutBalance"
                Layout.fillWidth: true
                Layout.preferredHeight: 46
                accent: panel.openedInBrowser || panel.uncertain
                text: panel.returnToTerms ? qsTr("Return to rental terms") : qsTr("Check balance and transactions")
                onClicked: panel.balanceRequested()
                onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                KeyNavigation.up: help.visible ? help : open.visible ? open : null
            }
        }
    }
}
