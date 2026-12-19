import QtQuick 2.9
import FogHubAccount 1.0 as Backend
import "FogHubApi.js" as Api

QtObject {
    id: dataSource
    property string kind
    property var options: null
    readonly property var gameAccount: kind === "games" || kind === "game" ? Backend.FogHubAccount : null
    readonly property bool signedIn: !!gameAccount && gameAccount.state === "signedIn"
    onSignedInChanged: { if (options) start(options) }
    readonly property bool favoriteGames: kind === "games" && !!options && options.mode === 12
    property int favoriteError: 0
    property var favoriteUpdates: ({})
    function isFavorite(game) {
        if (!signedIn || !game) return false
        var saved = favoriteUpdates[game.id]
        return saved === undefined ? favoriteGames || game.favorite === true : saved
    }
    readonly property Connections gameChanges: Connections {
        target: dataSource.gameAccount
        function onGameFavoriteFailed(id) {
            if (dataSource.kind === "game" ? dataSource.value && dataSource.value.id === id :
                    dataSource.loadedIds.has(id)) dataSource.favoriteError = id
        }
        function onGameFavoriteChanged(id, saved) {
            if (!dataSource.options || (dataSource.kind === "game" && dataSource.options.id !== id)) return
            if (dataSource.favoriteError === id) dataSource.favoriteError = 0
            var changes = Object.assign({}, dataSource.favoriteUpdates)
            changes[id] = saved
            dataSource.favoriteUpdates = changes
            if (dataSource.favoriteGames && !saved && dataSource.loadedIds.has(id)) {
                for (var i = 0; i < dataSource.rows.count; ++i) {
                    if (dataSource.rows.get(i).record.id === id) {
                        dataSource.rows.remove(i)
                        dataSource.loadedIds.delete(id)
                        break
                    }
                }
            }
            // A write can race a refresh or shift the next page of favorites.
            if (dataSource.refreshing || (dataSource.favoriteGames && (saved || dataSource.more || dataSource.busy))) {
                dataSource.cancel()
                dataSource.refresh()
            }
        }
    }
    property bool busy: false
    property bool failed: false
    property bool more: false
    property var value: null
    property int nextPage: 1
    property var pending: null
    property int generation: 0
    property bool refreshing: false
    property var loadedIds: new Set()
    readonly property ListModel rows: ListModel {}
    signal replacing()
    signal replaced()

    function cancel() {
        ++generation
        if (pending) pending.abort()
        pending = null
        busy = false
        refreshing = false
    }

    function clear() {
        cancel()
        favoriteUpdates = ({})
        favoriteError = 0
        options = null
        rows.clear()
        loadedIds = new Set()
        failed = false
        more = false
        value = null
        nextPage = 1
    }

    function start(parameters) {
        clear()
        options = parameters
        fetch()
    }

    function fetch() {
        if (busy || (favoriteGames && !signedIn)) return
        if (failed && refreshing) {
            refresh()
            return
        }
        if (nextPage > 1 && !more) return
        requestPage(++generation, nextPage, nextPage, null, loadedIds)
    }

    function retry() { if (failed) fetch() }

    function refresh() {
        if ((busy && refreshing) || (favoriteGames && !signedIn)) return
        cancel()
        refreshing = true
        requestPage(generation, 1, Math.max(1, nextPage - 1), [], new Set())
    }

    function requestPage(token, number, last, staged, ids) {
        var params = { page: number }
        for (var key in options) params[key] = options[key]
        failed = false
        busy = true
        var completed = false
        var handle = Api.request(kind, params, function(error, result) {
            completed = true
            if (token !== generation) return
            pending = null
            if (error) {
                failed = true
                busy = false
                return
            }
            if (result.more !== undefined) {
                var additions = result.items.filter(function(item) {
                    if (ids.has(item.id)) return false
                    ids.add(item.id)
                    return true
                })
                // Search has no last page number. A repeated or empty page is its end.
                var hasMore = result.more && (additions.length > 0 || !options.query || options.mode !== 0)
                if (staged) {
                    for (var i = 0; i < additions.length; ++i) staged.push(additions[i])
                    if (hasMore && number < last) {
                        requestPage(token, number + 1, last, staged, ids)
                        return
                    }
                    replacing()
                    rows.clear()
                    loadedIds = ids
                }
                var items = staged || additions
                for (var j = 0; j < items.length; ++j) rows.append({ record: items[j] })
                more = hasMore
                nextPage = number + 1
            } else {
                if (staged) replacing()
                value = result
            }
            refreshing = false
            busy = false
            if (staged) {
                favoriteUpdates = ({})
                favoriteError = 0
                replaced()
            }
        }, gameAccount)
        if (!completed && token === generation) pending = handle
    }

    Component.onDestruction: cancel()
}
