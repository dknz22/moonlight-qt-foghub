import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Controls.Material 2.2
import QtQuick.Layouts 1.3

Popup {
    id: dialog
    property bool ending: false
    property var microphone: null
    objectName: ending ? "rentalEndConfirmation" : "rentalConfirmation"
    property var offer: null
    property Item opener
    signal confirmed(var offer)
    signal dismissed(var offer)

    parent: Overlay.overlay
    anchors.centerIn: parent
    width: Math.min(460, parent ? Math.max(1, parent.width - 24) : 460)
    height: Math.min(parent ? Math.max(1, parent.height - 24) : 500, body.implicitHeight + 2 * padding)
    padding: width < 380 ? 14 : 22
    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    Overlay.modal: Rectangle { color: "#99000000" }
    Material.theme: Material.Dark
    Material.accent: "#83EACE"
    background: Rectangle { color: "#1B1D22"; border.color: "#50545C"; radius: 12 }

    function review(value, button) {
        opener = button
        offer = value
        scroll.contentY = 0
        open()
    }
    function submit() {
        if (!visible || !offer) return
        var reviewed = offer
        offer = null
        close()
        confirmed(reviewed)
    }
    onOpened: cancel.forceActiveFocus(Qt.TabFocusReason)
    onClosed: {
        var expired = offer
        offer = null
        if (expired) dismissed(expired)
        if (opener && opener.visible && opener.enabled) opener.forceActiveFocus(Qt.TabFocusReason)
    }
    contentItem: ColumnLayout {
        id: body
        spacing: dialog.width < 380 ? 10 : 16
        Keys.onBackPressed: dialog.close()
        Text {
            Layout.fillWidth: true
            text: dialog.ending ? qsTr("End this rental?") : qsTr("Start this rental?")
            color: "#FFFFFF"
            font.pixelSize: 24
            font.weight: Font.Bold
            wrapMode: Text.Wrap
        }
        Flickable {
            id: scroll
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredHeight: details.implicitHeight
            implicitHeight: details.implicitHeight
            contentWidth: width
            contentHeight: details.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            ScrollBar.vertical: ScrollBar {}
            ColumnLayout {
                id: details
                width: scroll.width - (scroll.contentHeight > scroll.height ? 10 : 0)
                spacing: dialog.width < 380 ? 8 : 12
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: summary.implicitHeight + 24
                    radius: 8
                    color: "#10393F"
                    ColumnLayout {
                        id: summary
                        x: 14
                        width: parent.width - 28
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 5
                        Text {
                            objectName: dialog.ending ? "rentalEndPc" : "rentalConfirmPc"
                            Layout.fillWidth: true
                            text: dialog.offer ? dialog.offer.name : ""
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            color: "#FFFFFF"
                            font.pixelSize: 20
                            font.weight: Font.DemiBold
                        }
                        Text {
                            objectName: dialog.ending ? "rentalEndSession" : "rentalConfirmRate"
                            Layout.fillWidth: true
                            text: !dialog.offer ? "" : dialog.ending ? qsTr("Session #%1").arg(String(dialog.offer.session)) :
                                                                      dialog.offer.rateText
                            color: "#83EACE"
                            font.pixelSize: 17
                            wrapMode: Text.Wrap
                        }
                        Text {
                            objectName: "rentalConfirmGame"
                            Layout.fillWidth: true
                            visible: !!text
                            text: dialog.offer && !dialog.ending ? [dialog.offer.title, dialog.offer.launcher].filter(Boolean).join(" · ") : ""
                            textFormat: Text.PlainText
                            color: "#FFFFFF"
                            font.pixelSize: 16
                            wrapMode: Text.Wrap
                        }
                        Text {
                            objectName: "rentalConfirmMetrics"
                            Layout.fillWidth: true
                            visible: !!text
                            text: dialog.offer && !dialog.ending ? dialog.offer.metrics : ""
                            color: "#D5EAE7"
                            font.pixelSize: 14
                            wrapMode: Text.Wrap
                        }
                    }
                }
                Text {
                    Layout.fillWidth: true
                    objectName: "rentalConfirmBilling"
                    visible: !!dialog.offer && (dialog.ending || dialog.offer.rate > 0 || dialog.offer.bonus > 0)
                    text: dialog.ending ? qsTr("Your rental of this PC will end.") :
                          dialog.offer && dialog.offer.bonus > 0 ?
                              (dialog.offer.useBonus ? qsTr("Use bonus minutes · %1 min available").arg(dialog.offer.bonus) :
                                                       qsTr("Earn minutes · Keep your %1 bonus min").arg(dialog.offer.bonus)) :
                              qsTr("Billing begins when the rental starts.")
                    color: "#D6D8DC"
                    font.pixelSize: 15
                    wrapMode: Text.Wrap
                }
                Text {
                    Layout.fillWidth: true
                    objectName: "rentalInsecureNotice"
                    visible: !dialog.ending && !!dialog.offer && dialog.offer.insecure
                    text: qsTr("FogHub will start this session in insecure mode.")
                    color: "#F8BF55"
                    font.pixelSize: 15
                    wrapMode: Text.Wrap
                }
            }
        }
        Switch {
            id: mic
            objectName: "confirmMicrophone"
            visible: !dialog.ending && !!dialog.microphone
            Layout.fillWidth: true
            checked: !!dialog.microphone && dialog.microphone.armed
            text: qsTr("Microphone in game")
            onToggled: dialog.microphone.armed = checked
            Keys.onReturnPressed: dialog.microphone.armed = !checked
            Keys.onEnterPressed: dialog.microphone.armed = !checked
            KeyNavigation.down: cancel
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            FogHubButton {
                id: cancel
                objectName: dialog.ending ? "rentalEndCancel" : "rentalCancel"
                Layout.fillWidth: true
                text: qsTr("Cancel")
                onClicked: dialog.close()
                KeyNavigation.up: mic.visible ? mic : null
                KeyNavigation.right: accept
            }
            FogHubButton {
                id: accept
                objectName: dialog.ending ? "rentalEndConfirm" : "rentalConfirm"
                Layout.fillWidth: true
                text: dialog.ending ? qsTr("End rental") : qsTr("Start rental")
                accent: true
                enabled: !!dialog.offer
                opacity: enabled ? 1 : 0.6
                onClicked: dialog.submit()
                KeyNavigation.up: mic.visible ? mic : null
                KeyNavigation.left: cancel
            }
        }
    }
}
