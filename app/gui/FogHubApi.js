.pragma library

var origin = "https://foghub.ru"
var pageSize = 24

function stringValue(value) {
    return typeof value === "string" ? value.trim() : ""
}

function integer(value) {
    return typeof value === "number" && value >= 0 && value <= 9007199254740991 &&
           Math.floor(value) === value ? value : null
}

function httpsImage(value) {
    var url = stringValue(value)
    if (url.indexOf("//") === 0)
        url = "https:" + url
    else if (url.charAt(0) === "/")
        url = origin + url
    // QML Image also accepts file and qrc URLs. Only accept a remote HTTPS host.
    return /^https:\/\/[a-z0-9.-]+(:[0-9]+)?([/?#][^\s\\]*)?$/i.test(url) ? url : ""
}

function game(row) {
    var banner = httpsImage(row.url_image)
    var capsule = httpsImage(row.url_capsule_image)
    var id = integer(row.id)
    var tags = Array.isArray(row.tags) ? row.tags : []
    var names = []
    for (var i = 0; i < tags.length; ++i) {
        var tag = tags[i]
        var name = stringValue(typeof tag === "string" ? tag : tag && tag.name)
        if (name)
            names.push(name)
    }
    return { id: id, name: stringValue(row.name) || stringValue(row.name_original) || qsTr("Game #%1").arg(id),
             image: banner || capsule, fallbackImage: banner && banner !== capsule ? capsule : "",
             tags: names, genre: names.join(", "), count: integer(row.fh_count),
             description: stringValue(row.description), favorite: row.is_favorite === true }
}

function pcRating(value) {
    return typeof value === "number" && value >= 0 && value <= 5 ? value : null
}

function pcTitle(name, merchant) {
    var label = stringValue(merchant)
    return label ? name + " · " + label : name
}

function pc(row, gameId) {
    var kopecks = integer(row.price)
    var ping = integer(row.ping)
    var id = integer(row.id)
    var launcher = ""
    if (gameId && Array.isArray(row.games)) {
        for (var i = 0; i < row.games.length; ++i) {
            if (row.games[i] && row.games[i].game_id === gameId) {
                launcher = stringValue(row.games[i].launcher_type)
                break
            }
        }
    }
    return { id: id, name: stringValue(row.name) || qsTr("PC #%1").arg(id), status: stringValue(row.status_text),
             merchant: stringValue(row.merchant),
             resolution: stringValue(row.resolution_text), virtualDisplay: row.virtual_display === true,
             microphone: typeof row.microphone === "boolean" && typeof row.streaming_microphone === "boolean" ?
                         row.microphone && row.streaming_microphone : null,
             bookingEnabled: !!row.booking && row.booking.enabled === true,
             freeInstall: typeof row.free_install === "boolean" ? row.free_install : null,
             ram: integer(row.ram), launcher: launcher,
             statusCode: integer(row.status), regionId: integer(row.region) || null,
             region: stringValue(row.region_name), gpu: stringValue(row.gpu), cpu: stringValue(row.cpu),
             ping: ping === null || ping > 2147483647 ? null : Math.max(4, ping),
             rating: pcRating(row.rating_total), hardwareRating: pcRating(row.rating_hardware),
             price: kopecks === null ? null : kopecks / 100 }
}

function displayModes(record) {
    if (!record) return ""
    var modes = (record.resolution || "").replace(/FULLHD/gi, "FHD").split("|")
            .map(function(mode) { return mode.trim() }).filter(Boolean)
    if (record.virtualDisplay && modes.indexOf("*") < 0) modes.push("*")
    return modes.join("|")
}

function launcherIcon(launcher) {
    if (!launcher) return ""
    return /^steam(\s|$)/i.test(launcher) ? "../res/foghub_steam.svg" : "../res/foghub_launcher.svg"
}

function installedGame(row) {
    var id = integer(row.game_id)
    return { id: id, name: stringValue(row.name) || qsTr("Game #%1").arg(id), image: httpsImage(row.url_capsule_image) || httpsImage(row.url_image),
             launcher: stringValue(row.launcher_type) }
}

function rows(items, convert) {
    if (!Array.isArray(items))
        throw new Error("Missing items")
    var list = []
    for (var i = 0; i < items.length; ++i) {
        var item = convert(items[i])
        if (!item.id)
            throw new Error("Missing item ID")
        list.push(item)
    }
    return list
}

function normalize(kind, body, options, path, page) {
    if (!body || (body.result !== undefined && body.result !== "success"))
        throw new Error("Unsuccessful response")
    if (kind === "pcCard") {
        var host = body.pc
        if (!host || host.id !== options.id)
            throw new Error("Unexpected PC ID")
        return { id: host.id, cpu: stringValue(host.cpu), gpu: stringValue(host.gpu),
                 ping: integer(host.ping), games: integer(host.game_count) }
    }
    if (kind === "game" || kind === "library") {
        var detail = kind === "game" ? game(body.game) : pc(body.pc)
        if (detail.id !== options.id)
            throw new Error("Unexpected detail ID")
        if (kind === "game") return detail
        return { pc: detail, games: rows(body.pc.games, installedGame) }
    }

    var items = rows(body.items, kind === "games" ? game : function(row) { return pc(row, options.id) })
    if (path.indexOf("game/search?") === 0) {
        if (!body.pagination || typeof body.pagination.more !== "boolean")
            throw new Error("Missing search pagination")
        return { items: items, more: body.pagination.more,
                 total: page === 1 && !body.pagination.more ? items.length : null }
    }

    var meta = body._meta
    if (!meta || !integer(meta.currentPage) || integer(meta.pageCount) === null)
        throw new Error("Missing catalog pagination")
    if (kind === "pcs" && options.fullScan)
        return { items: items, page: meta.currentPage, pageCount: meta.pageCount, total: integer(meta.totalCount) }
    if (meta.currentPage !== page)
        throw new Error("Unexpected catalog page")
    return { items: items, more: page < meta.pageCount, total: integer(meta.totalCount) }
}

function shortGameQuery(mode, query) {
    return mode === 0 && query.length > 0 && Array.from(query).length < 3
}

function requestPath(kind, options, page) {
    var query = stringValue(options.query)
    var nameFilter = query ? "&name=" + encodeURIComponent(query) : ""
    if (kind === "games") {
        var mode = options.mode === undefined ? 0 : integer(options.mode)
        if (mode === null || mode > 12)
            return ""
        if (mode === 0 && query) {
            if (shortGameQuery(mode, query))
                return ""
            return "game/search?q=" + encodeURIComponent(query) + "&page=" + page
        }
        return "game?mode=" + mode + "&page=" + page + "&per-page=" + pageSize + nameFilter
    }
    var id = options.id === undefined ? 0 : integer(options.id)
    if (kind === "pcs") {
        var regionId = options.regionId === undefined ? 0 : integer(options.regionId)
        if (id === null || regionId === null)
            return ""
        var size = options.fullScan ? 100 : pageSize
        return "pc?page=" + page + "&per-page=" + size + nameFilter +
               (id ? "&gameId=" + id : "") + (regionId ? "&region=" + regionId : "") +
               (options.sortById ? "&sort=id" : "") +
               "&fields=id,name,merchant,status,status_text,price,region,region_name,gpu,cpu,ping,rating_total,rating_hardware" +
               ",resolution_text,virtual_display,microphone,streaming_microphone,booking.enabled" +
               (id ? ",games.game_id,games.launcher_type&expand=games" : "")
    }
    if (!id)
        return ""
    if (kind === "pcCard")
        return "pc/view?id=" + id + "&fields=id,cpu,gpu,ping,game_count"
    if (kind === "game")
        return "game/view?id=" + id
    if (kind === "library")
        return "pc/view?id=" + id + "&expand=games"
    return ""
}

function request(kind, options, callback, gameAccount) {
    if (kind === "pcCatalog")
        return requestPcCatalog(options, callback)
    var xhr
    var pending = true
    function finish(error, result) {
        if (pending) {
            pending = false
            callback(error, result)
        }
    }
    var handle = { abort: function() {
        if (pending) {
            pending = false
            if (xhr)
                xhr.abort()
        }
    } }

    options = options || {}
    var page = options.page === undefined ? 1 : integer(options.page)
    var path
    try {
        path = page && requestPath(kind, options, page)
    } catch (error) {
        // encodeURIComponent rejects unpaired surrogates in user input.
    }
    if (!path) {
        finish("invalid-request")
        return handle
    }
    function receive(status, body) {
        if (!pending)
            return
        if (status < 200 || status >= 300) {
            finish(status ? "http-" + status : "network")
            return
        }
        var result
        try {
            result = normalize(kind, JSON.parse(body), options, path, page)
        } catch (error) {
            finish("response")
            return
        }
        finish(null, result)
    }
    try {
        if (kind === "games" || kind === "game") {
            xhr = gameAccount.getGameCatalog(path)
            xhr.completed.connect(receive)
        } else {
            xhr = new XMLHttpRequest()
            xhr.onreadystatechange = function() {
                if (xhr.readyState === XMLHttpRequest.DONE)
                    receive(xhr.status, xhr.responseText)
            }
            xhr.open("GET", origin + "/gamer/" + path)
            xhr.send()
        }
    } catch (error) {
        finish("network")
    }
    return handle
}

function requestPcCatalog(options, callback) {
    options = options || {}
    var params = { id: options.id, query: options.query, page: 1, fullScan: true, sortById: false }
    var ranked = new Map()
    var seen = new Set()
    var previousCount = null
    var previousTotal = null
    var drifted = false
    var activeRequest

    function verifyMembership() {
        // Keep the observed FogHub ranks. A second pass in ID order supplies any
        // missing PCs, updates their metadata and removes PCs that have left.
        if (params.sortById) {
            callback("catalog-changed")
            return
        }
        params.sortById = true
        params.page = 1
        seen.clear()
        previousTotal = null
        drifted = false
        fetchPage()
    }

    function receive(error, result) {
        if (error) {
            callback(error)
            return
        }
        if (result.page !== params.page || (!result.items.length && result.page < result.pageCount)) {
            verifyMembership()
            return
        }
        var totalChanged = previousTotal !== null && result.total !== null && previousTotal !== result.total
        if (params.page > 1 && (previousCount !== result.pageCount || totalChanged))
            drifted = true
        previousCount = result.pageCount
        if (result.total !== null)
            previousTotal = result.total
        for (var i = 0; i < result.items.length; ++i) {
            var item = result.items[i]
            if (seen.has(item.id))
                drifted = true
            seen.add(item.id)
            ranked.set(item.id, item)
        }
        if (params.sortById && drifted) {
            callback("catalog-changed")
            return
        }
        if (result.page < result.pageCount) {
            ++params.page
            fetchPage()
            return
        }
        if (drifted || (previousTotal !== null && seen.size !== previousTotal)) {
            verifyMembership()
            return
        }

        var items = []
        var regions = []
        var byRegion = new Map()
        ranked.forEach(function(item) {
            if (!seen.has(item.id))
                return
            items.push(item)
            if (item.regionId) {
                var region = byRegion.get(item.regionId)
                if (!region) {
                    region = { id: item.regionId, name: item.region }
                    byRegion.set(region.id, region)
                    regions.push(region)
                } else if (item.region) {
                    region.name = item.region
                }
            }
        })
        callback(null, { items: items, regions: regions })
    }

    function fetchPage() {
        activeRequest = request("pcs", params, receive)
    }
    fetchPage()
    return { abort: function() { activeRequest.abort() } }
}

function filterComputers(items, filters) {
    filters = filters || {}
    function meets(value, limit, minimum) {
        if (typeof limit !== "number" || limit < 0)
            return true
        return typeof value === "number" && (minimum ? value >= limit : value <= limit)
    }
    var selected = items.filter(function(item) {
        return (!filters.regionId || item.regionId === filters.regionId) &&
               meets(item.ping, filters.maxPing, false) && meets(item.price, filters.maxPrice, false) &&
               meets(item.rating, filters.minRating, true)
    })
    var key = filters.order
    if (key === "price" || key === "ping" || key === "rating") {
        selected.sort(function(a, b) {
            var left = a[key]
            var right = b[key]
            if ((left == null) !== (right == null))
                return left == null ? 1 : -1
            if (left != null && left !== right)
                return key === "rating" ? right - left : left - right
            return a.id - b.id
        })
    }
    // Favorites come from the account model rather than the public PC endpoint.
    return selected.map(function(item) {
        return stringValue(item.name) ? item : Object.assign({}, item, {name: qsTr("PC #%1").arg(item.id)})
    })
}
