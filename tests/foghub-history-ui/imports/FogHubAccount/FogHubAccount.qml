pragma Singleton
import QtQuick 2.9

QtObject {
    property var pendingGameFavorites: []
    property bool gameDesired
    signal gameFavoriteChanged(int id, bool favorite)
    signal gameFavoriteFailed(int id)
    function setGameFavorite(id, desired) {
        gameDesired = desired
        pendingGameFavorites = pendingGameFavorites.concat([id])
    }
    function finishGame(ok) {
        var id = pendingGameFavorites[0]
        pendingGameFavorites = []
        if (ok) gameFavoriteChanged(id, gameDesired)
        else gameFavoriteFailed(id)
    }
    property string state: "signedIn"
    property bool busy: false
    property string userName: "Test player"
    property int balanceKopecks: 0
    property string error: ""
    readonly property QtObject favorites: QtObject {
        property var records: ({})
        property int revision: 0
        property int pcId: 0
        property string pcName: ""
        property string editorState: "idle"
        property string editorError: ""
        property string note: ""
        property string savedNote: ""
        readonly property bool editorLoaded: editorState === "ready"
        readonly property bool isFavorite: revision >= 0 && membership(pcId) === "yes"
        readonly property bool dirty: note !== savedNote
        readonly property bool conflict: false
        property var items: []
        property var regions: []
        property int listGameId: 0
        property string listQuery: ""
        property string listState: "idle"
        property string listError: ""
        signal listChanged()
        function loadList(game, query) {
            listGameId = game
            listQuery = query
            listState = "ready"
            listChanged()
        }
        signal favoriteChanged(int pcId)
        signal saved(int pcId)
        function membership(id) { return records[id] !== undefined ? "yes" : "no" }
        function openEditor(id) {
            pcId = id
            savedNote = records[id] || ""
            note = savedNote
            editorState = "ready"
        }
        function closeEditor() { editorState = "idle"; pcId = 0; note = ""; savedNote = "" }
        function refreshEditor() { openEditor(pcId) }
        function setNote(value) { note = value }
        function save() { records[pcId] = note; revision++; favoriteChanged(pcId); saved(pcId) }
        function remove() { delete records[pcId]; revision++; favoriteChanged(pcId); saved(pcId) }
        function acceptServerNote() { note = savedNote }
    }
    signal rentalEnded(var sessionId, int pcId)
    signal reviewSaved(var sessionId, int pcId)
    function refresh() { balanceKopecks = 12345 }
}
