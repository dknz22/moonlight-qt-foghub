import QtQuick 2.9

QtObject {
    objectName: "endStub"
    property var account
    property var sessionId: 0
    property int pcId: 0
    property string state: "idle"
    property string error: ""
    property int confirmations: 0
    property int posts: 0
    property int statusChecks: 0
    signal changed()
    onStateChanged: changed()

    function prepare(session, pc) {
        if (sessionId === session && pcId === pc && state !== "error") return
        sessionId = session
        pcId = pc
        error = ""
        state = "ready"
    }
    function cancel() {
        state = "idle"
        sessionId = pcId = 0
        error = ""
    }
    function confirm(session, pc) {
        confirmations++
        if (state !== "ready" || session !== sessionId || pc !== pcId || account.state !== "signedIn") return
        state = "checking"
    }
    function finishPreflight() {
        if (state !== "checking") return
        posts++
        state = "ending"
    }
    function checkStatus() {
        if (state !== "uncertain") return
        statusChecks++
        state = "verifying"
    }
    function finishClosed() {
        var ended = sessionId, computer = pcId
        state = "closed"
        account.rentalEnded(ended, computer)
    }
}
