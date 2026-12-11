import QtQuick 2.9

QtObject {
    objectName: "quoteStub"
    property var account
    property string state: "idle"
    property string pcName: ""
    property real priceKopecks: -1
    property real balanceKopecks: 0
    property real availableMinutes: -1
    property real bonusMinutes: -1
    property int loads: 0
    property int requestedPc: 0
    property int requestedGame: 0
    property string startState: "idle"
    property string startError: ""
    property bool requiresPin: true
    property bool resume: false
    property bool startedHere: false
    property bool waitingForRestore: false
    property bool hint: false
    property var pcInfo: ({})
    property var gameInfo: ({})
    property bool useBonus: false
    property bool insecure: false
    property int sessionId: 0
    readonly property bool canStart: state === "ready" && (requiresPin !== resume) && !startError &&
                                     (startState === "idle" || startState === "changed")
    property int confirmations: 0
    property int statusChecks: 0
    property bool recoveryCheck: false
    property var requestedSessionId: 0
    property string activeAccessState: "idle"
    property string activeAccessError: ""
    property int accessRequests: 0
    signal activeAccessReady()
    signal changed()
    onStartStateChanged: changed()
    onSessionIdChanged: changed()
    onActiveAccessStateChanged: changed()

    function acceptPairedStart() {
        confirmations++
        recoveryCheck = false
        startState = "checking"
    }

    function checkStartStatus() {
        statusChecks++
        recoveryCheck = true
        startState = "checking"
    }

    function cancelStartCheck() {
        if (startState === "checking" && !recoveryCheck) startState = "idle"
        if (activeAccessState === "checking") activeAccessState = "idle"
    }

    function load(pcId, gameId, repeatHint) {
        loads++
        requestedPc = pcId
        requestedGame = gameId
        hint = !!repeatHint
        requestedSessionId = 0
        respond("loading", "", -1, 0, -1, -1)
    }
    function loadSession(pcId, sessionId) {
        loads++
        requestedPc = pcId
        requestedSessionId = sessionId
        respond("loading", "", -1, 0, -1, -1)
    }
    function setActive(id) {
        sessionId = id
        startState = "active"
        activeAccessState = "ready"
    }
    function requestActiveAccess() {
        accessRequests++
        activeAccessState = "checking"
    }
    function finishActiveAccess() {
        activeAccessState = "ready"
        activeAccessReady()
    }

    function respond(nextState, name, rate, balance, minutes, bonus) {
        pcName = name
        priceKopecks = rate
        balanceKopecks = balance
        availableMinutes = minutes
        bonusMinutes = bonus
        if (nextState === "ready" && !(bonus > 0)) useBonus = false
        state = nextState
    }
}
