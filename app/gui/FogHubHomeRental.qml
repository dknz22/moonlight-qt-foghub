import QtQuick 2.9
import FogHubRentalTerms 1.0 as Rental
import FogHubRentalPairing 1.0 as Pairing
import ComputerManager 1.0 as Native

Column {
    id: footer
    property int pcId
    property var account
    property bool bound: false
    property Item tile
    readonly property bool activeRental: bound && terms.startState === "active" && terms.sessionId > 0
    property bool canReturn: false
    readonly property bool canContinue: bound && terms.canStart && terms.resume && !terms.requiresPin
    readonly property bool canReconnect: bound && terms.canStart && (canContinue || terms.requiresPin)
    // Keep the focused action on screen during a background read. Its destination
    // requests fresh terms or verifies the exact active session before proceeding.
    property var previousOffer: null
    readonly property var offer: !bound ? null : !activeRental && terms.state === "loading" && previousOffer && previousOffer.pc === pcId ?
                                 previousOffer : { pc: pcId, session: activeRental ? terms.sessionId : 0,
                                     canReturn: canReturn, canContinue: canContinue, canReconnect: canReconnect }
    readonly property Item firstButton: primary.visible ? primary : fresh.visible ? fresh : null
    signal selected(string action, var sessionId)
    spacing: 6

    Rental.FogHubRentalTerms { id: terms; account: footer.account; onChanged: footer.checkAccess() }
    Pairing.FogHubRentalPairing { id: pairing; onChanged: footer.checkAccess() }
    function checkAccess() {
        canReturn = bound && !!terms && !!pairing && terms.startState === "active" &&
                    terms.activeAccessState === "ready" && pairing.hasSavedHost(Native.ComputerManager, terms)
    }
    function reload() {
        previousOffer = offer
        bound = pcId > 0 && !!account && account.state === "signedIn" &&
                pairing.hasRepeatBinding(Native.ComputerManager, terms, pcId)
        if (bound) terms.load(pcId, 0, true)
    }
    Timer { id: initialRead; interval: 0; onTriggered: footer.reload() }
    Component.onCompleted: initialRead.restart()
    onPcIdChanged: initialRead.restart()
    Timer { interval: 60000; repeat: true; running: footer.visible; onTriggered: footer.reload() }
    Rectangle { width: parent.width; height: 1; color: "#454B53"; visible: status.visible }
    Text {
        id: status
        visible: footer.bound
        text: footer.offer && footer.offer.session ? qsTr("Rental active") : footer.offer && footer.offer.canReconnect ? qsTr("Rental ended") :
              terms.state === "loading" ? qsTr("Checking rental…") :
              terms.state === "busy" ? qsTr("PC is busy") : qsTr("Rental currently unavailable")
        color: footer.activeRental ? "#83EACE" : "#BCBEC5"; font.pixelSize: 13
    }
    FogHubButton {
        id: primary
        objectName: "homeRentalPrimary"
        width: parent.width; height: 36
        visible: !!footer.offer && (footer.offer.session > 0 || footer.offer.canContinue)
        enabled: !!footer.offer && (footer.offer.canReturn || footer.offer.canContinue)
        opacity: enabled ? 1 : 0.6
        accent: true
        onActiveFocusChanged: if (activeFocus) Qt.callLater(footer.reveal, primary)
        text: footer.offer && footer.offer.session ? qsTr("Return to session") : qsTr("Continue")
        onClicked: if (footer.offer) footer.selected(footer.offer.session ? "return" : "continue", footer.offer.session)
        KeyNavigation.up: footer.tile
        Keys.onDownPressed: {
            if (fresh.visible) fresh.forceActiveFocus(Qt.TabFocusReason)
            else footer.focusNextRow()
        }
    }
    FogHubButton {
        id: fresh
        objectName: "homeRentalFresh"
        width: parent.width; height: 36
        visible: !!footer.offer && footer.offer.canReconnect && !footer.offer.session
        marked: true
        onActiveFocusChanged: if (activeFocus) Qt.callLater(footer.reveal, fresh)
        text: qsTr("Connect again")
        onClicked: footer.selected("fresh", 0)
        KeyNavigation.up: primary.visible ? primary : footer.tile
        Keys.onDownPressed: footer.focusNextRow()
    }
    function focusNextRow() {
        if (!tile) return
        tile.grid.forceActiveFocus(Qt.TabFocusReason)
        tile.grid.moveCurrentIndexDown()
    }
    function reveal(button) {
        if (!tile || !button || !button.activeFocus) return
        var grid = tile.grid
        if (grid.currentIndex !== tile.rowIndex) {
            grid.currentIndex = tile.rowIndex
            button.forceActiveFocus(Qt.TabFocusReason)
        }
        grid.positionViewAtIndex(tile.rowIndex, GridView.Contain)
        var top = button.mapToItem(grid.contentItem, 0, 0).y
        if (top < grid.contentY) grid.contentY = top
        else if (top + button.height > grid.contentY + grid.height)
            grid.contentY = top + button.height - grid.height
    }
}
