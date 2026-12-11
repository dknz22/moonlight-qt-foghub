import QtQuick 2.9

QtObject {
    objectName: "settingsController"
    property var account
    property string state: "idle"
    property var values: ({})
    property string error
    property string errorField
    property int loads: 0
    property int writes: 0
    property string mode
    property var lastDraft: ({})
    signal changed()
    signal saved()
    function load(type) {
        loads++
        mode = type
        state = "loading"
        error = errorField = ""
        changed()
    }
    function receive(next) {
        values = next || (mode === "profile" ? {region:"61",interval:"3",resume:true,only_fh:false,with_2fa:false} :
                                {notify_favorite_pc:true,notify_favorite_game:false,notify_save:false,
                                 notify_cloud_save:true,notify_session:false,notify_pc_offline:true})
        state = "ready"
        error = errorField = ""
        changed()
    }
    function save(draft) {
        if (state !== "ready") return
        writes++
        lastDraft = Object.assign({}, draft)
        state = "saving"
        error = errorField = ""
        changed()
    }
    function reject(code, field) {
        state = field ? "ready" : "error"
        error = code
        errorField = field || ""
        changed()
    }
    function finish() { state = "ready"; changed(); saved() }
}
