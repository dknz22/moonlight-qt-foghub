import QtQuick 2.9

QtObject {
    objectName: "pairingStub"
    property string state: "idle"
    property int requests: 0
    property int openCalls: 0
    property var startTarget: null
    property bool savedHost: false
    property bool approvedBonus: false
    property bool approvedRepeat: false
    signal changed()
    signal hostReady(int computerIndex, string computerName)
    onStateChanged: changed()
    onSavedHostChanged: changed()
    function startForTerms(manager, terms) {
        requests++
        approvedBonus = terms.useBonus
        approvedRepeat = terms.resume
        if (terms.resume) {
            state = savedHost ? "submitted" : "pairChanged"
            if (savedHost) terms.acceptPairedStart()
            return
        }
        startTarget = terms
        state = "searching"
    }
    function finishPairing() {
        if (state !== "searching" || !startTarget) return
        var target = startTarget
        startTarget = null
        state = "submitted"
        target.acceptPairedStart()
    }
    function hasSavedHost(manager, terms) {
        return savedHost
    }
    function hasRepeatBinding(manager, terms, pcId) { return savedHost }
    function openForActive(manager, terms) {
        openCalls++
        state = savedHost ? "checkingHost" : "hostUnavailable"
    }
    function reset() {
        startTarget = null
        state = "idle"
    }
}
