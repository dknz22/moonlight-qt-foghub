import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3
import FogHubRentalTerms 1.0 as Backend
import FogHubRentalEnd 1.0 as End
import FogHubWallet 1.0 as Wallet
import FogHubRentalPairing 1.0 as Pairing
import "FogHubApi.js" as Api
import ComputerManager 1.0 as Native

FogHubPage {
    id: page
    objectName: qsTr("Rental terms")
    property int pcId
    property int gameId
    property string gameName
    property var libraryGame: null
    readonly property var matchingGame: libraryGame && libraryGame.id === selectedGameId ? libraryGame : null
    readonly property string launcher: (quoteGame && quoteGame.launcher) || (matchingGame && matchingGame.launcher) || ""
    readonly property var features: Object.assign({}, pc && pc.id === pcId ? pc : {}, quotePc || {})
    property var expectedSessionId: 0
    property var previousSessionId: 0
    property bool reviewEndOnLoad: false
    property string homeAction: ""
    function runHomeAction() {
        if (!homeAction || !current || !signedIn) return
        if (homeAction === "return" && savedHost && activeRental) {
            homeAction = ""
            continueRental()
        } else if (canReview) {
            var action = homeAction
            homeAction = ""
            if (action === "continue" && canResumeRental) reviewStart()
            if (action === "fresh" && hadPair && terms.requiresPin) reviewStart()
        }
    }
    onSavedHostChanged: if (homeAction) Qt.callLater(runHomeAction)
    onCanReviewChanged: if (homeAction) Qt.callLater(runHomeAction)
    property string pcName
    property var pc: null
    property var account: null

    property bool needsLoad: true
    property bool returningFromPlans: false
    property bool returningFromBookmark: false
    StackView.onActivated: if (returningFromBookmark) {
        returningFromBookmark = false
        Qt.callLater(function() { if (page.current && bookmark.enabled) bookmark.forceActiveFocus(Qt.TabFocusReason) })
    }
    property var selectedPlanId: 0
    property var pairingOffer: null
    property var resumeRequest: null
    property bool openAfterStart: false
    property bool hadPair: false
    property bool reviewFreshQuote: false
    property bool savedHost: false
    property var endedSessionId: 0
    property var endShortcutSession: 0
    property bool restoreEndFocus: false
    property bool leftHistoryAccount: false
    property real lastRate: -1
    property real replacedRate: -1
    readonly property bool current: StackView.status === StackView.Active
    readonly property bool signedIn: !!account && account.state === "signedIn"
    readonly property bool restoring: !!account && account.state === "restoring" && account.busy
    readonly property bool needsSignIn: !restoring && (!signedIn || terms.state === "session")
    readonly property bool hasQuoteDetails: signedIn && startState !== "active" && (terms.state === "ready" || terms.state === "busy")
    readonly property bool quoted: hasQuoteDetails && terms.priceKopecks >= 0
    readonly property bool estimated: signedIn && !expectedSessionId && startState !== "active" && (terms.state === "forbidden" ||
                                                   (terms.state === "busy" && !quoted))
    readonly property real rate: quoted ? terms.priceKopecks :
                                 pc && typeof pc.price === "number" && isFinite(pc.price) && pc.price >= 0 ?
                                     Math.round(pc.price * 100) : -1
    readonly property bool hasBalance: quoted || (estimated && typeof account.balanceKopecks === "number")
    readonly property real balance: quoted ? terms.balanceKopecks : hasBalance ? account.balanceKopecks : 0
    readonly property real minutes: !hasBalance || rate <= 0 ? -1 : quoted ? terms.availableMinutes :
                                    Math.floor(Math.max(0, balance) * 60 / rate)
    readonly property bool freeRate: quoted && rate === 0
    readonly property bool hasBonus: quoted && terms.bonusMinutes >= 0
    readonly property bool bonusChoice: quoted && terms.state === "ready" && !expectedSessionId && terms.bonusMinutes > 0
    readonly property string machineName: ((hasQuoteDetails || activeRental) && terms.pcName) || pcName ||
                                          (pc && pc.name) || qsTr("PC #%1").arg(pcId)
    readonly property string merchant: (activeRental && terms.pcInfo.merchant) || features.merchant || ""
    readonly property var quotePc: hasQuoteDetails ? terms.pcInfo : null
    readonly property var quoteGame: hasQuoteDetails && terms.gameInfo.id > 0 && (!gameId || terms.gameInfo.id === gameId) ? terms.gameInfo : null
    readonly property int selectedGameId: quoteGame ? quoteGame.id : gameId
    readonly property string selectedGame: !selectedGameId || startState === "active" || expectedSessionId ? "" :
                                          (quoteGame && quoteGame.name) || gameName || qsTr("Game #%1").arg(selectedGameId)
    readonly property string machineDetails: {
        var state = statusText(features) || features.statusText
        return [state, features.region].filter(Boolean).join(" · ")
    }
    readonly property string metrics: {
        if (startState === "active" || expectedSessionId) return ""
        var labels = []
        var ping = metric("ping")
        var rating = metric("rating")
        var hardware = metric("hardwareRating")
        if (ping !== null) labels.push(qsTr("Ping %1 ms").arg(ping))
        if (rating !== null) labels.push(qsTr("Rating %1/5").arg(rating.toLocaleString(Qt.locale(), 'f', 1)))
        if (hardware !== null) labels.push(qsTr("Hardware %1/5").arg(hardware.toLocaleString(Qt.locale(), 'f', 1)))
        return labels.join(" · ")
    }
    readonly property bool loading: restoring || (signedIn && (startState === "active" ?
                                                   terms.activeAccessState === "checking" :
                                                   startState === "idle" && terms.state === "loading"))
    readonly property string startState: signedIn ? terms.startState : "idle"
    readonly property bool activeRental: startState === "active" && terms.sessionId > 0 && terms.sessionId !== endedSessionId &&
                                         (!expectedSessionId || expectedSessionId === terms.sessionId)
    readonly property var endTargetId: current && activeRental ? terms.sessionId : 0
    readonly property string endState: endTargetId && closer.sessionId === endTargetId && closer.pcId === pcId ? closer.state : "idle"
    readonly property bool endBusy: endState === "checking" || endState === "ending" || endState === "verifying"
    readonly property bool endUnknown: endState === "uncertain"
    readonly property bool endNeedsRefresh: endState === "error"
    readonly property bool pending: endBusy || !!pairingOffer || !!resumeRequest || startState === "checking" ||
                                    startState === "pairing" || startState === "starting"
    readonly property bool uncertain: startState === "uncertain"
    readonly property bool pairingChanged: pairingController.state === "pairChanged" || terms.startError === "binding"
    readonly property bool canReview: current && !expectedSessionId && !pairingChanged && quoted && terms.canStart &&
                                      !pending && !uncertain && startState !== "active"
    readonly property bool canResumeRental: canReview && hadPair && terms.resume && !terms.requiresPin
    readonly property bool offerCurrent: !!confirmation.offer && sameOffer(confirmation.offer)
    readonly property bool endOfferCurrent: !!endDialog.offer && sameEndTarget(endDialog.offer)
    readonly property var displayedOffer: current && signedIn && quoted && !expectedSessionId && startState !== "active" ?
            {pc: pcId, game: selectedGameId, account: account, name: page.machineName, rate: rate, rateText: rateLabel.text,
             title: selectedGame, launcher: launcher, metrics: metrics,
             balance: balance, bonus: terms.bonusMinutes, resume: terms.resume, requiresPin: terms.requiresPin,
             useBonus: terms.useBonus, insecure: terms.insecure} : null
    entryFocus: needsSignIn ? signIn : uncertain || endUnknown ? check : endNeedsRefresh || pairingChanged ? refresh : pending ? scroll : resume.visible ? resume :
                startButton.visible && !endedSessionId && !returningFromPlans ? startButton : topUp.visible ? topUp : scroll

    Backend.FogHubRentalTerms { id: terms; account: page.account }
    Backend.FogHubVoice {
        id: voice
        objectName: "rentalVoice"
        property var consentSession: 0
        onArmedChanged: consentSession = armed ? terms.sessionId : 0
    }
    readonly property alias micController: voice
    readonly property bool supportsVoice: voice.available && signedIn &&
        (activeRental ? terms.pcInfo.microphone === true : features.microphone === true)
    End.FogHubRentalEnd {
        id: closer
        account: page.account
        onChanged: if (state === "closed") {
            var owner = account, session = sessionId, computer = pcId
            Qt.callLater(function() { if (owner === page.account) page.rentalClosed(session, computer) })
        }
    }
    Connections {
        target: page.account
        function onRentalEnded(sessionId, pcId) { page.rentalClosed(sessionId, pcId) }
    }
    Wallet.FogHubWallet { id: wallet; account: page.account }
    Pairing.FogHubRentalPairing {
        id: pairingController
        onChanged: {
            if (state !== "searching") page.pairingOffer = null
            if (state === "hostUnavailable" || (state === "idle" && page.resumeRequest && page.resumeRequest.openingHost))
                page.resumeRequest = null
            page.updateSavedHost()
            if (page.openAfterStart) Qt.callLater(page.openStartedRental)
        }
        onHostReady: function(computerIndex, computerName) {
            if (!page.matchesResume() || !page.resumeRequest.openingHost || computerIndex < 0) return
            page.resumeRequest = null
            page.needsLoad = true
            voice.bind(terms, computerName)
            stackView.push("qrc:/gui/AppView.qml", {computerIndex: computerIndex, objectName: computerName,
                           showGames: true, fogHubRental: true, rentalAccount: page.account,
                           rentalPcId: page.pcId, rentalSessionId: terms.sessionId,
                           rentalVoice: voice.available ? voice : null})
        }
    }
    Connections {
        target: terms
        function onChanged() {
            if (voice.armed) {
                if ((voice.consentSession && voice.consentSession !== terms.sessionId) ||
                        terms.startError === "closed" || terms.startError === "changed")
                    voice.armed = false
                else if (terms.sessionId) voice.consentSession = terms.sessionId
            }
            page.updateSavedHost()
            if (page.openAfterStart) Qt.callLater(page.openStartedRental)
            if (page.reviewFreshQuote && (terms.startState === "active" ||
                    (terms.state !== "loading" && terms.state !== "idle"))) {
                page.reviewFreshQuote = false
                if (terms.canStart && terms.requiresPin)
                    Qt.callLater(function() {
                        if (page.current && terms.requiresPin) page.reviewStart()
                    })
            }
            if (page.reviewEndOnLoad && terms.startState === "error") page.reviewEndOnLoad = false
            if (page.resumeRequest && (!page.matchesResume() || terms.activeAccessState === "error"))
                page.resumeRequest = null
        }
        function onActiveAccessReady() {
            if (!page.matchesResume() || page.resumeRequest.openingHost || terms.activeAccessState !== "ready") return
            page.updateSavedHost()
            if (!page.savedHost) {
                page.resumeRequest = null
                return
            }
            page.resumeRequest.openingHost = true
            pairingController.openForActive(Native.ComputerManager, terms)
        }
    }
    FogHubRentalConfirmation {
        id: confirmation
        microphone: page.supportsVoice ? voice : null
        onDismissed: function(offer) {
            if (page.hadPair && offer.requiresPin && page.sameOffer(offer)) page.refreshTerms()
        }
        onClosed: Qt.callLater(function() {
            if (page.current && !confirmation.visible && page.pairingChanged && refresh.enabled)
                refresh.forceActiveFocus(Qt.TabFocusReason)
        })
        onConfirmed: function(offer) {
            if (!page.sameOffer(offer)) return
            pairingController.reset()
            page.pairingOffer = offer
            page.openAfterStart = true
            var home = stackView.get(0)
            pairingController.startForTerms(Native.ComputerManager, terms, home && home.computerModel || null)
        }
    }
    FogHubRentalConfirmation {
        id: endDialog
        ending: true
        onConfirmed: function(offer) {
            if (page.sameEndTarget(offer) && !page.pending && closer.state === "ready")
                closer.confirm(offer.session, offer.pc)
        }
        onDismissed: function(offer) {
            var returnToDetail = page.sameEndTarget(offer) && page.shouldLeaveEndShortcut(offer.session)
            if (offer.account === page.account && offer.session === closer.sessionId && offer.pc === closer.pcId &&
                    closer.state === "ready") closer.cancel()
            if (returnToDetail) stackView.pop()
        }
        onClosed: Qt.callLater(page.focusEndAction)
    }

    onOfferCurrentChanged: if (!offerCurrent && confirmation.visible && confirmation.offer) confirmation.close()
    onEndOfferCurrentChanged: if (!endOfferCurrent && endDialog.visible && endDialog.offer) endDialog.close()
    onEndTargetIdChanged: syncEndTarget()
    onEndUnknownChanged: if (endUnknown) Qt.callLater(focusEndAction)
    onEndNeedsRefreshChanged: if (endNeedsRefresh) Qt.callLater(focusEndAction)
    onDisplayedOfferChanged: if (pairingOffer && !sameOfferDetails(pairingOffer)) {
        pairingOffer = null
        pairingController.reset()
    }

    onCurrentChanged: if (current) loadIfNeeded()
    onQuotedChanged: if (quoted) Qt.callLater(rememberRate)
    onRateChanged: if (quoted) Qt.callLater(rememberRate)
    StackView.onDeactivating: {
        voice.test(false)
        homeAction = ""
        reviewEndOnLoad = false
        if (terms.activeAccessState === "checking" || resumeRequest) needsLoad = true
        cancelActions()
    }
    onAccountChanged: {
        if (voice) voice.armed = false
        endedSessionId = 0
        endShortcutSession = 0
        needsLoad = true
        if (pairingOffer || resumeRequest) cancelActions()
        Qt.callLater(loadIfNeeded)
    }
    onSignedInChanged: {
        needsLoad = true
        if (!signedIn) {
            if (voice) voice.armed = false
            homeAction = ""
            if (previousSessionId) leftHistoryAccount = true
            replacedRate = lastRate = -1
            selectedPlanId = 0
            endedSessionId = 0
            endShortcutSession = 0
            cancelActions()
        }
        Qt.callLater(loadIfNeeded)
    }
    onEstimatedChanged: if (estimated && !account.busy) account.refresh()

    function loadIfNeeded() {
        if (current && previousSessionId && leftHistoryAccount) {
            stackView.pop()
            return
        }
        if (!current || !needsLoad || !signedIn) return
        needsLoad = false
        if (expectedSessionId) terms.loadSession(pcId, expectedSessionId)
        else {
            hadPair = pairingController.hasRepeatBinding(Native.ComputerManager, terms, pcId)
            terms.load(pcId, gameId, hadPair && homeAction !== "fresh")
        }
    }
    function rememberRate() {
        if (!quoted || terms.state !== "ready") return
        if (lastRate >= 0 && lastRate !== rate) replacedRate = lastRate
        lastRate = rate
    }
    function metric(key) {
        if (quotePc && typeof quotePc[key] === "number") return quotePc[key]
        return pc && pc.id === pcId && typeof pc[key] === "number" ? pc[key] : null
    }
    function cancelActions() {
        openAfterStart = false
        reviewFreshQuote = false
        pairingOffer = null
        resumeRequest = null
        if (pairingController) pairingController.reset()
        if (terms) terms.cancelStartCheck()
    }
    function refreshTerms() {
        if (pending) return
        if (endNeedsRefresh) closer.cancel()
        cancelActions()
        needsLoad = true
        loadIfNeeded()
    }
    function updateSavedHost() {
        savedHost = !!terms && !!pairingController && !!account && account.state === "signedIn" &&
                    terms.startState === "active" && terms.sessionId > 0 &&
                    (!expectedSessionId || expectedSessionId === terms.sessionId) &&
                    terms.activeAccessState === "ready" && pairingController.hasSavedHost(Native.ComputerManager, terms)
    }
    function matchesResume() {
        return !!resumeRequest && current && !endBusy && !endUnknown && activeRental && !!account && account.state === "signedIn" &&
               resumeRequest.account === account && resumeRequest.pc === pcId &&
               terms.startState === "active" && resumeRequest.session === terms.sessionId &&
               (!expectedSessionId || expectedSessionId === terms.sessionId)
    }
    function continueRental() {
        if (!current || pending || endUnknown || !activeRental || !savedHost) return
        resumeRequest = {account: account, pc: pcId, session: terms.sessionId, openingHost: false}
        terms.requestActiveAccess()
    }
    function openStartedRental() {
        if (!openAfterStart || !current || !terms.startedHere) return
        updateSavedHost()
        if (!savedHost ||
                (!terms.resume && pairingController.state !== "paired")) return
        openAfterStart = false
        continueRental()
    }
    function openProfile() {
        needsLoad = true
        stackView.push("qrc:/gui/FogHubProfile.qml", {returnAfterSignIn: true})
    }
    function openPlans() {
        returningFromPlans = true
        needsLoad = true
        var plans = stackView.push("qrc:/gui/FogHubTopUp.qml", {
            wallet: wallet, selectedPlanId: selectedPlanId, returnToTerms: true
        })
        if (plans) plans.planSelected.connect(rememberPlan)
    }
    function rememberPlan(id) { selectedPlanId = id }
    function sameEndTarget(offer) {
        return !!offer && current && signedIn && offer.session === endTargetId && offer.pc === pcId &&
               offer.account === account && offer.name === page.machineName
    }
    function syncEndTarget() {
        if (!closer) return
        if (endDialog && endDialog.visible && !sameEndTarget(endDialog.offer)) endDialog.close()
        if (closer.sessionId !== endTargetId || closer.pcId !== pcId) {
            closer.cancel()
            if (endTargetId) closer.prepare(endTargetId, pcId)
        }
        if (endTargetId && reviewEndOnLoad && expectedSessionId === endTargetId) {
            reviewEndOnLoad = false
            endShortcutSession = endTargetId
            var session = endTargetId, owner = account
            Qt.callLater(function() { if (endTargetId === session && account === owner) reviewEnd() })
        }
    }
    function reviewEnd() {
        if (!endTargetId || pending || endUnknown || endNeedsRefresh || endDialog.visible) return
        closer.prepare(endTargetId, pcId)
        if (closer.state === "ready" && closer.sessionId === endTargetId && closer.pcId === pcId)
            endDialog.review({account: account, pc: pcId, session: endTargetId, name: page.machineName}, endButton)
    }
    function shouldLeaveEndShortcut(session) {
        return current && endShortcutSession === session && expectedSessionId === session && page.StackView.index > 0
    }
    function focusEndAction() {
        if (!current || endDialog.visible) return
        if (endUnknown) check.forceActiveFocus(Qt.TabFocusReason)
        else if (endNeedsRefresh && refresh.visible && refresh.enabled) refresh.forceActiveFocus(Qt.TabFocusReason)
        else if (restoreEndFocus && entryFocus && entryFocus.visible && entryFocus.enabled) {
            restoreEndFocus = false
            entryFocus.forceActiveFocus(Qt.TabFocusReason)
        }
    }
    function rentalClosed(session, computer) {
        if (!signedIn || computer !== pcId || session <= 0 || session === endedSessionId ||
                (session !== expectedSessionId && session !== terms.sessionId && session !== closer.sessionId)) return
        endedSessionId = session
        voice.armed = false
        cancelActions()
        if (shouldLeaveEndShortcut(session)) {
            stackView.pop()
            return
        }
        restoreEndFocus = true
        needsLoad = true
        loadIfNeeded()
        Qt.callLater(focusEndAction)
    }
    function endFeedback() {
        if (!signedIn) return ""
        if (endState === "checking") return qsTr("Checking session #%1 before ending the rental…").arg(String(endTargetId))
        if (endState === "ending") return qsTr("Ending session #%1…").arg(String(endTargetId))
        if (endState === "verifying") return qsTr("Checking whether session #%1 has ended…").arg(String(endTargetId))
        if (endUnknown) return qsTr("FogHub could not confirm whether session #%1 ended. Check its status.").arg(String(endTargetId))
        if (endState === "ready" && closer.error === "active") return qsTr("Session #%1 is still active.").arg(String(endTargetId))
        if (endState === "error") {
            switch (closer.error) {
            case "changed": return qsTr("The active rental on this PC has changed. Refresh to see the current session.")
            case "missing": return qsTr("FogHub could not find this session. Refresh to see its current status.")
            case "forbidden": return qsTr("FogHub declined the request to end this rental.")
            case "network": return qsTr("Couldn’t reach FogHub. Check your connection and try again.")
            case "limited": return qsTr("Too many requests. Try again later.")
            case "session": return qsTr("Sign in again to check this rental.")
            default: return qsTr("Couldn’t verify the end of this rental. Refresh to see its current status.")
            }
        }
        return endedSessionId && !activeRental ? qsTr("Session #%1 has ended.").arg(String(endedSessionId)) : ""
    }
    function reviewStart() {
        if (!canReview || (terms.resume && !canResumeRental) || confirmation.visible) return
        replacedRate = -1
        confirmation.review(displayedOffer, startButton)
    }
    function requestFreshQuote() {
        if (!canResumeRental) return
        reviewFreshQuote = true
        terms.load(pcId, gameId, false)
    }
    function sameOffer(offer) {
        return canReview && sameOfferDetails(offer)
    }
    function sameOfferDetails(offer) {
        var currentOffer = displayedOffer
        return !!currentOffer && offer.pc === currentOffer.pc && offer.game === currentOffer.game &&
               offer.account === currentOffer.account && offer.name === currentOffer.name &&
               offer.rate === currentOffer.rate && offer.balance === currentOffer.balance &&
               offer.bonus === currentOffer.bonus && offer.requiresPin === currentOffer.requiresPin &&
               offer.useBonus === currentOffer.useBonus && offer.insecure === currentOffer.insecure &&
               offer.resume === currentOffer.resume && offer.title === currentOffer.title && offer.launcher === currentOffer.launcher
    }
    function money(kopecks) {
        return qsTr("%1 ₽").arg((kopecks / 100).toLocaleString(Qt.locale(), 'f', kopecks % 100 ? 2 : 0))
    }
    function minutesText(value) {
        return qsTr("%1 min").arg(Number(value).toLocaleString(Qt.locale(), 'f', 0))
    }
    function startProblem(code) {
        switch (code) {
        case "pin": return qsTr("FogHub could not complete pairing with this PC.")
        case "binding": return qsTr("The saved pairing has changed. Refresh the rental terms.")
        case "insecure": return qsTr("This PC requires an insecure connection.")
        case "unsupported": return qsTr("FogHub could not offer a new rental for this PC.")
        case "busy": return qsTr("This PC is busy.")
        case "forbidden": return qsTr("FogHub declined the rental request.")
        case "missing": return qsTr("This PC or game is no longer available.")
        case "closed": return qsTr("This rental has ended.")
        case "changed": return qsTr("The active rental on this PC has changed.")
        case "limited": return qsTr("Too many requests. Try again later.")
        case "network": return qsTr("Couldn’t reach FogHub. Check your connection and try again.")
        case "service": return qsTr("FogHub is unavailable. Try again later.")
        default: return qsTr("Couldn’t start the rental. Refresh the terms before trying again.")
        }
    }
    function feedback() {
        if (restoring) return qsTr("Restoring your account…")
        if (needsSignIn) return qsTr("Sign in to see your balance and the rental terms for this PC.")
        if (endBusy || endUnknown || (endedSessionId && terms.sessionId === endedSessionId &&
                (startState === "active" || terms.startError === "closed"))) return ""
        if (pairingOffer) return pairingOffer.resume ? qsTr("Checking the saved Moonlight pairing…") :
                                                     qsTr("Pairing with this PC in Moonlight…")
        switch (startState) {
        case "checking": return qsTr("Checking the rental with FogHub…")
        case "pairing": return qsTr("Confirming pairing with FogHub…")
        case "starting": return qsTr("Starting the rental…")
        case "changed": return qsTr("The rental terms changed. Review the updated terms before starting.")
        case "active": {
            if (!activeRental) return qsTr("The active rental on this PC has changed.")
            if (terms.waitingForRestore) return qsTr("Restoring the saved pairing. This takes about 25 seconds…")
            if (terms.activeAccessState === "checking" || resumeRequest)
                return qsTr("Checking access to this PC…")
            if (terms.activeAccessState === "error" || pairingController.state === "hostUnavailable")
                return qsTr("Couldn’t open this PC in Moonlight. Refresh to check again.")
            if (terms.activeAccessState === "ready")
                return savedHost ? qsTr("This device is paired with this PC in Moonlight.") :
                                   qsTr("This device has no saved Moonlight pairing for this PC.")
            return ""
        }
        case "uncertain": return qsTr("FogHub could not confirm whether the rental started. Check its status.")
        case "error": return startProblem(terms.startError)
        }
        if (pairingController.state === "failed" || pairingController.state === "inUse" ||
                pairingController.state === "known")
            return qsTr("Moonlight could not pair with this PC for a new rental. Refresh the terms and try again.")
        if (pairingController.state === "pairChanged")
            return qsTr("The saved pairing has changed. Refresh the rental terms.")
        if (quoted && terms.state === "ready" && !terms.canStart && terms.startError)
            return startProblem(terms.startError)
        if (quoted && terms.state === "ready" && replacedRate >= 0)
            return qsTr("The hourly rate has changed. Check the new rate before starting.")
        switch (terms.state) {
        case "loading": return qsTr("Loading rental terms…")
        case "busy": return qsTr("This PC is busy.")
        case "forbidden": return qsTr("FogHub could not provide rental terms for this PC.")
        case "missing": return qsTr("This PC or game is no longer available.")
        case "network": return qsTr("Couldn’t reach FogHub. Check your connection and try again.")
        case "invalid": return qsTr("FogHub returned incomplete rental terms. Try again.")
        case "service": return qsTr("FogHub is unavailable. Try again later.")
        }
        return ""
    }

    Keys.onPressed: function(event) {
        var delta = 0
        if (event.key === Qt.Key_PageUp || event.key === Qt.Key_Up) delta = -1
        else if (event.key === Qt.Key_PageDown || event.key === Qt.Key_Down) delta = 1
        if (delta && scroll.contentHeight > scroll.height) {
            scroll.contentY = Math.max(0, Math.min(scroll.contentHeight - scroll.height,
                                                   scroll.contentY + delta * scroll.height * 0.8))
            event.accepted = true
        }
    }

    ColumnLayout {
        anchors.fill: parent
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
            function reveal(item) {
                var y = item.mapToItem(contentItem, 0, 0).y
                if (y < contentY) contentY = Math.max(0, y - 6)
                else if (y + item.height > contentY + height)
                    contentY = Math.max(0, Math.min(contentHeight - height, y + item.height + 6 - height))
            }

            ColumnLayout {
                id: form
                y: page.gutter
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(page.bodyWidth, 1080)
                spacing: 16
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: heading.implicitHeight + 36
                    radius: 10
                    color: "#10393F"
                    ColumnLayout {
                        id: heading
                        x: 18
                        width: parent.width - 36
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4
                        RowLayout {
                            Layout.fillWidth: true
                            Image {
                                visible: form.width >= 520
                                Layout.preferredWidth: 36
                                Layout.preferredHeight: 36
                                source: "../res/desktop_windows-48px.svg"
                            }
                            FogHubPcTitle {
                                objectName: "rentalPcName"
                                Layout.fillWidth: true
                                name: page.machineName
                                merchant: page.merchant
                                nameSize: page.width < 600 ? 25 : 31
                                heading: true
                            }
                            ColumnLayout {
                                visible: !page.activeRental && !page.expectedSessionId
                                spacing: 1
                                Text {
                                    Layout.alignment: Qt.AlignRight
                                    Layout.maximumWidth: heading.width * 0.45
                                    wrapMode: Text.Wrap
                                    horizontalAlignment: Text.AlignRight
                                    text: page.quoted ? (page.previousSessionId ? qsTr("New rental · Hourly rate") : qsTr("Hourly rate")) :
                                                        qsTr("Catalog rate")
                                    color: "#83EACE"
                                    font.pixelSize: 14
                                }
                                Text {
                                    id: rateLabel
                                    objectName: "rentalRate"
                                    Layout.alignment: Qt.AlignRight
                                    Layout.maximumWidth: heading.width * 0.45
                                    text: page.rate < 0 ? qsTr("Unavailable") : page.rate === 0 ? qsTr("Free") :
                                          qsTr("%1/h").arg(page.money(page.rate))
                                    color: "#FFFFFF"
                                    font.pixelSize: page.width < 600 ? 20 : 26
                                    font.weight: Font.DemiBold
                                    wrapMode: Text.Wrap
                                }
                            }
                            FogHubBookmarkButton {
                                id: bookmark
                                objectName: "rentalBookmark"
                                pcId: page.pcId
                                pcName: page.machineName
                                favorites: page.account ? page.account.favorites : null
                                enabled: pcId > 0 && !page.pending && !page.restoring
                                onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                                KeyNavigation.down: featuresPanel.toggle.visible ? featuresPanel.toggle : bonusChoices.visible ? spend : mic.visible ? mic.toggle : page.entryFocus
                                onClicked: {
                                    if (!page.current || !enabled) return
                                    page.returningFromBookmark = true
                                    stackView.push("qrc:/gui/FogHubBookmark.qml", {account: page.account, pcId: pcId, pcName: pcName})
                                }
                            }
                        }
                        Text {
                            Layout.fillWidth: true
                            visible: !!text
                            text: page.machineDetails
                            textFormat: Text.PlainText
                            color: "#D5EAE7"
                            font.pixelSize: 15
                            wrapMode: Text.Wrap
                        }
                        Text {
                            objectName: "rentalMetrics"
                            Layout.fillWidth: true
                            visible: !!text
                            text: page.metrics
                            color: "#D5EAE7"
                            font.pixelSize: 14
                            wrapMode: Text.Wrap
                        }
                        Rectangle {
                            visible: !!page.selectedGame
                            Layout.topMargin: 8
                            Layout.bottomMargin: 6
                            Layout.fillWidth: true
                            implicitHeight: 1
                            color: "#396067"
                        }
                        RowLayout {
                            visible: !!page.selectedGame
                            Layout.fillWidth: true
                            spacing: 10
                            FogHubArt {
                                visible: !!artworkUrl.toString() && form.width >= 480
                                artworkUrl: (page.matchingGame && page.matchingGame.image) || ""
                                Layout.preferredWidth: 104
                                Layout.preferredHeight: 49
                            }
                            Image {
                                visible: !!page.launcher
                                source: Api.launcherIcon(page.launcher)
                                Layout.preferredWidth: 20
                                Layout.preferredHeight: 20
                            }
                            Text {
                                objectName: "rentalGame"
                                Layout.fillWidth: true
                                text: [page.selectedGame, page.launcher].filter(Boolean).join(" · ")
                                color: "#FFFFFF"
                                textFormat: Text.PlainText
                                font.pixelSize: 17
                                font.weight: Font.DemiBold
                                wrapMode: Text.Wrap
                            }
                            Image {
                                visible: !!page.matchingGame && page.matchingGame.fhCloud === true
                                source: "../res/foghub_cloud.svg"
                                Layout.preferredWidth: 22
                                Layout.preferredHeight: 22
                                Accessible.name: qsTr("FH Cloud")
                            }
                        }
                        Text {
                            objectName: "rentalSession"
                            Layout.topMargin: 6
                            Layout.fillWidth: true
                            visible: page.activeRental
                            text: visible ? qsTr("Active rental · Session #%1").arg(String(terms.sessionId)) : ""
                            color: "#83EACE"
                            font.pixelSize: 17
                            font.weight: Font.DemiBold
                            wrapMode: Text.Wrap
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    visible: !!message.text || !!endStatus.text
                    spacing: 10
                    BusyIndicator {
                        Layout.preferredWidth: 26
                        Layout.preferredHeight: 26
                        visible: page.loading || page.pending
                        running: visible
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Text {
                            id: endStatus
                            objectName: "rentalEndStatus"
                            Layout.fillWidth: true
                            visible: !!text
                            text: page.endFeedback()
                            color: page.endUnknown || page.endState === "error" ? "#F8BF55" :
                                   page.endBusy ? "#BCBEC5" : "#83EACE"
                            font.pixelSize: 16
                            wrapMode: Text.Wrap
                        }
                        Text {
                            id: message
                            objectName: "rentalStartStatus"
                            Layout.fillWidth: true
                            visible: !!text
                            text: page.feedback()
                            color: page.activeRental ? (terms.activeAccessState === "error" || pairingController.state === "hostUnavailable" ?
                                                        "#FF958D" : page.savedHost && !page.resumeRequest ? "#83EACE" : "#BCBEC5") :
                                   page.loading || page.pending || page.needsSignIn ? "#BCBEC5" : "#F8BF55"
                            font.pixelSize: 16
                            wrapMode: Text.Wrap
                        }
                    }
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: form.width >= 780 ? 2 : 1
                    columnSpacing: 16
                    rowSpacing: 12
                    FogHubRentalFeatures {
                        id: featuresPanel
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.alignment: Qt.AlignTop
                        record: page.activeRental || page.expectedSessionId ? null : page.features
                        toggle.KeyNavigation.up: bookmark
                        toggle.KeyNavigation.down: bonusChoices.visible ? spend : mic.visible ? mic.toggle : page.entryFocus
                        toggle.onActiveFocusChanged: if (toggle.activeFocus) scroll.reveal(toggle)
                        onExpandedChanged: Qt.callLater(function() { scroll.reveal(featuresPanel) })
                    }
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: facts.implicitHeight + 28
                        Layout.preferredWidth: 1
                        Layout.alignment: Qt.AlignTop
                        visible: page.hasBalance || page.hasBonus
                        color: "#282B31"
                        radius: 10
                        Column {
                            id: facts
                            x: 16
                            width: parent.width - 32
                            y: 14
                            Text {
                                width: parent.width
                                text: qsTr("Rental cost")
                                font.pixelSize: 20
                                font.weight: Font.DemiBold
                                color: "#FFFFFF"
                                wrapMode: Text.Wrap
                            }
                            Repeater {
                                model: ["rentalBalance", "rentalTime", "rentalBonus"]
                                delegate: Item {
                                    id: fact
                                    width: facts.width
                                    visible: index === 0 ? page.hasBalance :
                                             index === 1 ? (page.minutes >= 0 || page.freeRate) : page.hasBonus
                                    height: row.implicitHeight + 24
                                    Rectangle {
                                        width: parent.width
                                        height: 1
                                        visible: index !== 0
                                        color: "#50545C"
                                    }
                                    RowLayout {
                                        id: row
                                        width: parent.width
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: 12
                                        Text {
                                            Layout.fillWidth: true
                                            text: index === 0 ? (page.estimated ? qsTr("Profile balance") : qsTr("Balance")) :
                                                  index === 1 ? (page.estimated ? qsTr("Estimated time") : qsTr("Time covered by balance")) :
                                                                qsTr("Bonus time")
                                            color: "#BCBEC5"
                                            font.pixelSize: 15
                                            wrapMode: Text.Wrap
                                        }
                                        Text {
                                            objectName: modelData
                                            Layout.maximumWidth: row.width * 0.53
                                            text: !fact.visible ? "" : index === 0 ? page.money(page.balance) :
                                                  index === 1 && page.freeRate ? qsTr("No balance needed") :
                                                  page.minutesText(index === 1 ? page.minutes : terms.bonusMinutes)
                                            color: index === 2 ? "#83EACE" : "#FFFFFF"
                                            font.pixelSize: 17
                                            font.weight: Font.DemiBold
                                            horizontalAlignment: Text.AlignRight
                                            wrapMode: Text.Wrap
                                        }
                                    }
                                }
                            }
                            GridLayout {
                                id: bonusChoices
                                Layout.fillWidth: true
                                visible: page.bonusChoice
                                enabled: page.canReview
                                columns: 1
                                width: facts.width
                                columnSpacing: 8
                                rowSpacing: 8
                                FogHubButton {
                                    id: spend
                                    objectName: "rentalSpendBonus"
                                    Layout.fillWidth: true
                                    text: qsTr("Use bonus minutes")
                                    marked: terms.useBonus
                                    leadingIcon: marked ? "../res/foghub_plan_check.svg" : ""
                                    Accessible.role: Accessible.RadioButton
                                    Accessible.checked: marked
                                    onClicked: if (page.canReview && page.bonusChoice) terms.useBonus = true
                                    onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                                    KeyNavigation.right: earn
                                    KeyNavigation.up: featuresPanel.toggle.visible ? featuresPanel.toggle : bookmark
                                    KeyNavigation.down: earn
                                }
                                FogHubButton {
                                    id: earn
                                    objectName: "rentalEarnBonus"
                                    Layout.fillWidth: true
                                    text: qsTr("Earn minutes")
                                    marked: !terms.useBonus
                                    leadingIcon: marked ? "../res/foghub_plan_check.svg" : ""
                                    Accessible.role: Accessible.RadioButton
                                    Accessible.checked: marked
                                    onClicked: if (page.canReview && page.bonusChoice) terms.useBonus = false
                                    onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                                    KeyNavigation.left: spend
                                    KeyNavigation.up: spend
                                    KeyNavigation.down: mic.visible ? mic.toggle : startButton
                                }
                            }
                        }
                    }
                }
                FogHubMicCard {
                    id: mic
                    Layout.fillWidth: true
                    voice: page.micController
                    visible: page.supportsVoice && (page.quoted || page.activeRental)
                    enabled: !page.pending
                    above: bonusChoices.visible ? earn : featuresPanel.toggle.visible ? featuresPanel.toggle : bookmark
                    below: page.entryFocus
                    onReveal: scroll.reveal(mic)
                }
                Text {
                    Layout.fillWidth: true
                    visible: page.estimated && page.minutes >= 0
                    text: qsTr("The estimate uses the catalog rate and your last known profile balance.")
                    color: "#BCBEC5"
                    font.pixelSize: 14
                    wrapMode: Text.Wrap
                }
                Text {
                    Layout.fillWidth: true
                    visible: page.hasBalance && page.rate > 0 && page.balance < page.rate
                    text: qsTr("Your balance covers less than one hour at this rate.")
                    color: "#F8BF55"
                    font.pixelSize: 15
                    wrapMode: Text.Wrap
                }
            }
        }
        GridLayout {
            id: actions
            Layout.alignment: Qt.AlignHCenter
            Layout.fillWidth: true
            Layout.maximumWidth: form.width
            Layout.topMargin: 8
            Layout.bottomMargin: page.gutter
            visible: !page.restoring
            columns: width < 285 ? 1 : width < 600 ? 2 :
                     connectAgain.visible || (endButton.visible && resume.visible) ? 4 :
                     startButton.visible || endButton.visible || resume.visible ? 3 : 2
            columnSpacing: 8
            rowSpacing: 8
            FogHubButton {
                id: signIn
                objectName: "rentalSignIn"
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                visible: page.needsSignIn
                text: qsTr("Sign in")
                accent: true
                onClicked: page.openProfile()
            }
            FogHubButton {
                id: startButton
                objectName: "rentalStart"
                Layout.fillWidth: true
                Layout.columnSpan: actions.columns === 2 && !connectAgain.visible ? 2 : 1
                Layout.preferredHeight: 44
                visible: page.canResumeRental || (page.canReview && terms.requiresPin)
                text: page.canResumeRental ? qsTr("Continue") : page.hadPair ? qsTr("Connect again") : qsTr("Connect")
                accent: true
                onActiveFocusChanged: if (activeFocus) page.returningFromPlans = false
                onClicked: page.reviewStart()
                Keys.onUpPressed: function(event) {
                    if (mic.visible) mic.settings.forceActiveFocus(Qt.TabFocusReason)
                    else if (bonusChoices.visible && bonusChoices.enabled)
                        (terms.useBonus ? spend : earn).forceActiveFocus(Qt.TabFocusReason)
                    else if (featuresPanel.toggle.visible) featuresPanel.toggle.forceActiveFocus(Qt.TabFocusReason)
                    else if (bookmark.enabled) bookmark.forceActiveFocus(Qt.TabFocusReason)
                    else event.accepted = false
                }
                KeyNavigation.right: connectAgain.visible ? connectAgain : topUp
                KeyNavigation.down: connectAgain.visible ? connectAgain : topUp
            }
            FogHubButton {
                id: connectAgain
                objectName: "rentalConnectAgain"
                Layout.fillWidth: true
                visible: page.canResumeRental
                text: qsTr("Connect again")
                KeyNavigation.up: startButton
                KeyNavigation.left: startButton
                KeyNavigation.right: topUp
                KeyNavigation.down: topUp
                onClicked: page.requestFreshQuote()
            }
            FogHubButton {
                id: resume
                objectName: "rentalContinue"
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                visible: page.current && page.activeRental && !page.endUnknown && !page.endNeedsRefresh &&
                         (page.savedHost || !!page.resumeRequest)
                enabled: !page.pending
                opacity: enabled ? 1 : 0.6
                text: qsTr("Continue")
                accent: true
                onClicked: page.continueRental()
                KeyNavigation.up: mic.visible ? mic.settings : bookmark
                KeyNavigation.right: endButton.visible ? endButton : topUp
                KeyNavigation.down: actions.columns === 1 && endButton.visible ? endButton : topUp
            }
            FogHubButton {
                id: endButton
                objectName: "rentalEnd"
                Layout.fillWidth: true
                Layout.columnSpan: actions.columns === 2 && !resume.visible ? 2 : 1
                Layout.preferredHeight: 44
                visible: page.endTargetId > 0 && !page.endUnknown && !page.endNeedsRefresh
                enabled: !page.pending
                opacity: enabled ? 1 : 0.6
                text: qsTr("End rental")
                onClicked: page.reviewEnd()
                KeyNavigation.left: resume.visible ? resume : null
                KeyNavigation.right: topUp
                KeyNavigation.up: resume.visible ? resume : mic.visible ? mic.settings : null
                KeyNavigation.down: actions.columns === 2 && resume.visible ? refresh : topUp
            }
            FogHubButton {
                id: check
                objectName: "rentalCheckStatus"
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                visible: page.uncertain || page.endUnknown
                text: qsTr("Check rental status")
                accent: true
                onClicked: {
                    if (page.endUnknown) closer.checkStatus()
                    else if (page.uncertain) terms.checkStartStatus()
                }
                KeyNavigation.right: topUp
                KeyNavigation.down: topUp
            }
            FogHubButton {
                id: topUp
                objectName: "rentalTopUp"
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                visible: page.signedIn && !page.needsSignIn
                text: qsTr("Top up balance")
                enabled: !page.pending
                opacity: enabled ? 1 : 0.6
                accent: !startButton.visible && !check.visible && !resume.visible
                onClicked: page.openPlans()
                KeyNavigation.right: refresh.enabled ? refresh : null
                KeyNavigation.left: endButton.visible ? endButton : startButton.visible ? startButton : check.visible ? check : null
                KeyNavigation.up: resume.visible && actions.columns === 2 ? resume :
                                  endButton.visible ? endButton : startButton.visible ? startButton : check.visible ? check : null
                KeyNavigation.down: actions.columns === 1 && refresh.enabled ? refresh : null
            }
            FogHubButton {
                id: refresh
                objectName: "rentalRefresh"
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                visible: topUp.visible && !page.uncertain && !page.endUnknown
                enabled: !page.pending && (!page.loading || page.endNeedsRefresh)
                opacity: enabled ? 1 : 0.6
                text: qsTr("Refresh")
                onClicked: page.refreshTerms()
                KeyNavigation.left: topUp
                KeyNavigation.up: actions.columns === 1 ? topUp : actions.columns === 2 && endButton.visible ? endButton : null
            }
        }
    }
}
