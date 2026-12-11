import QtQuick 2.9

QtObject {
    objectName: "reviewStub"
    property var account
    property var sessionId: 0
    property int pcId: 0
    property string state: "idle"
    property string error: ""
    property bool loaded: false
    property bool hasReview: false
    property int rating: 0
    property string comment: ""
    property int savedRating: 0
    property string savedComment: ""
    property string answer: ""
    property bool ratingConflict: false
    property bool commentConflict: false
    property bool ratingError: false
    property bool commentError: false
    readonly property int commentLength: (comment.match(/[\uD800-\uDBFF][\uDC00-\uDFFF]|[\s\S]/g) || []).length
    property int loads: 0
    property int saves: 0
    property int refreshes: 0
    signal saved()

    function load(id, pc) {
        sessionId = id
        pcId = pc
        state = "loading"
        loads++
    }
    function respond(value, message, reply) {
        rating = savedRating = value
        comment = savedComment = message
        answer = reply
        hasReview = value > 0
        error = ""
        loaded = true
        state = "ready"
    }
    function save() {
        if (state !== "ready") return
        saves++
        state = "checking"
    }
    function refresh() {
        refreshes++
        state = "loading"
    }
    function useSaved() {
        if (ratingConflict) rating = savedRating
        if (commentConflict) comment = savedComment
        ratingConflict = commentConflict = false
    }
    function finishSaved() {
        var id = sessionId
        var pc = pcId
        state = "saved"
        saved()
        account.reviewSaved(id, pc)
    }
    function cancel() {
        sessionId = pcId = 0
        state = "idle"
        loaded = false
    }
}
