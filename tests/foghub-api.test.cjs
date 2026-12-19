const assert = require("node:assert/strict");
const { readFileSync } = require("node:fs");
const path = require("node:path");
const { test } = require("node:test");
const vm = require("node:vm");

// Run the QML JavaScript against the same envelopes as the public API.
// The transport is controlled so an aborted reply can arrive after a retry.
function client() {
    let xhr;
    class Transport {
        open(method, url) {
            assert.equal(method, "GET");
            this.url = new URL(url);
        }
        send() { xhr = this; }
        abort() { this.reply(0, null); }
        reply(status, body) {
            this.status = status;
            this.responseText = JSON.stringify(body);
            this.readyState = 4;
            this.onreadystatechange();
        }
    }
    Transport.DONE = 4;
    const gameAccount = {
        getGameCatalog(path) {
            xhr = {
                url: new URL(path, "https://foghub.ru/gamer/"),
                completed: {connect(callback) { xhr.receive = callback; }},
                reply(status, body) { this.receive(status, JSON.stringify(body)); },
                abort() { this.reply(0, null); }
            };
            return xhr;
        }
    };
    const api = vm.createContext({
        XMLHttpRequest: Transport,
        qsTr: text => ({arg: value => text.replace("%1", String(value))})
    });
    const file = path.join(__dirname, "../app/gui/FogHubApi.js");
    const source = readFileSync(file, "utf8").replace(/^\.pragma library\s*/, "");
    vm.runInContext(source, api);
    return {
        get latest() { return xhr; },
        filter: api.filterComputers,
        modes: api.displayModes,
        title: api.pcTitle,
        start(kind, options) {
            const calls = [];
            xhr = null;
            const handle = api.request(kind, options, (error, result) => calls.push({ error, result }), gameAccount);
            return { calls, handle, xhr };
        }
    };
}

test("saved PC card reads metadata by ID independently of host availability", () => {
    const api = client();
    const { xhr, calls } = api.start("pcCard", { id: 17 });
    assert.equal(xhr.url.pathname, "/gamer/pc/view");
    assert.equal(xhr.url.searchParams.get("id"), "17");
    assert.equal(xhr.url.searchParams.has("expand"), false);
    xhr.reply(200, { pc: { id: 17, status: 0, ping: 2, game_count: 0, cpu: " Ryzen ", gpu: "RTX" } });
    assert.deepEqual({ ...calls[0].result }, { id: 17, ping: 2, games: 0, cpu: "Ryzen", gpu: "RTX" });
    const missing = api.start("pcCard", { id: 17 });
    missing.xhr.reply(200, { pc: { id: 17, ping: -1 } });
    assert.equal(missing.calls[0].result.ping, null);
    assert.equal(missing.calls[0].result.games, null);
    const mismatch = api.start("pcCard", { id: 17 });
    mismatch.xhr.reply(200, { pc: { id: 18 } });
    assert.ok(mismatch.calls[0].error);
});

test("favorite games use filtered catalog mode and account membership", () => {
    const api = client();
    const list = api.start("games", { mode: 12, query: "Po" });
    assert.equal(list.xhr.url.searchParams.get("mode"), "12");
    assert.equal(list.xhr.url.searchParams.get("name"), "Po");
    const game = { id: 660, name: "Portal 2", is_favorite: true };
    list.xhr.reply(200, { items: [game], _meta: { currentPage: 1, pageCount: 1, totalCount: 1 } });
    assert.equal(list.calls[0].result.items[0].favorite, true);
    const detail = api.start("game", { id: 660 });
    detail.xhr.reply(200, { game });
    assert.equal(detail.calls[0].result.favorite, true);
    const search = api.start("games", { query: "Portal" });
    search.xhr.reply(200, { items: [game], pagination: { more: false } });
    assert.equal(search.calls[0].result.items[0].favorite, true);
    assert.equal(api.start("games", { mode: 13 }).xhr, null);
});

test("catalog pages and filtered collections use the list envelope and FogHub PC count", () => {
    const { xhr, calls } = client().start("games", { mode: 1, query: " co ", page: 2 });
    assert.equal(xhr.url.pathname, "/gamer/game");
    assert.equal(xhr.url.searchParams.get("mode"), "1");
    assert.equal(xhr.url.searchParams.get("name"), "co");
    assert.equal(xhr.url.searchParams.get("page"), "2");
    xhr.reply(200, {
        items: [{ id: 660, name: "Portal 2", pc_count: 144, fh_count: 33, tags: [{ name: "Экшены" }] }],
        _meta: { currentPage: 2, pageCount: 3, totalCount: 70 }
    });
    const { items, more, total } = calls[0].result;
    assert.equal(items[0].count, 33);
    assert.equal(items[0].genre, "Экшены");
    assert.equal(more, true);
    assert.equal(total, 70);
});

test("search encodes the whole query and follows its independent more flag", () => {
    const api = client();
    const { xhr, calls } = api.start("games", { query: "  Ёж & Sim  ", page: 2 });
    assert.equal(xhr.url.pathname, "/gamer/game/search");
    assert.equal(xhr.url.searchParams.get("q"), "Ёж & Sim");
    assert.equal(xhr.url.searchParams.get("page"), "2");
    xhr.reply(200, { items: [{ id: 715, name: "Portal", pc_count: 114 }], pagination: { more: true } });
    assert.equal(calls[0].result.items[0].count, null);
    assert.equal(calls[0].result.more, true);
    assert.equal(calls[0].result.total, null);
    assert.equal(api.start("games", { query: "🚀a" }).xhr, null);
});

test("detail uses full-size HTTPS artwork with a valid fallback and matches the requested game", () => {
    const api = client();
    const { xhr, calls } = api.start("game", { id: 660 });
    assert.equal(xhr.url.pathname, "/gamer/game/view");
    xhr.reply(200, { result: "success", game: { id: 660, name: "Portal 2", description: "Test chambers",
        url_image: "file:///local.jpg", url_capsule_image: "//cdn.example.com/capsule.jpg" } });
    assert.equal(calls[0].result.image, "https://cdn.example.com/capsule.jpg");
    assert.equal(calls[0].result.description, "Test chambers");
    const changed = api.start("game", { id: 660 });
    changed.xhr.reply(200, { result: "success", game: { id: 715, name: "Portal" } });
    assert.ok(changed.calls[0].error);
});

test("unnamed records and mixed tag shapes survive the catalog and library transports", () => {
    const api = client();
    const detail = api.start("game", {id:84});
    detail.xhr.reply(200, {game:{id:84, tags:[" Fast ", null, {name:"Two, three"}, {}]}});
    assert.equal(detail.calls[0].result.name, "Game #84");
    assert.deepEqual(Array.from(detail.calls[0].result.tags), ["Fast", "Two, three"]);
    const library = api.start("library", {id:19});
    library.xhr.reply(200, {pc:{id:19, name:" ", games:[{game_id:84, name:""}]}});
    assert.equal(library.calls[0].result.pc.name, "PC #19");
    assert.equal(library.calls[0].result.games[0].name, "Game #84");
});

test("PC list maps kopecks, preserves zeroes and keeps missing readings unknown", () => {
    const { xhr, calls } = client().start("pcs", { id: 660, query: " X18 ", page: 1 });
    assert.equal(xhr.url.pathname, "/gamer/pc");
    assert.equal(xhr.url.searchParams.get("gameId"), "660");
    assert.equal(xhr.url.searchParams.get("name"), "X18");
    assert.ok(xhr.url.searchParams.get("fields").split(",").includes("rating_hardware"));
    xhr.reply(200, { items: [{ id: 1010, name: "1737X18", status: 1, status_text: "Онлайн", price: 3250,
        region_name: "Москва", gpu: "RTX 4070 SUPER 12 Gb", cpu: "Ryzen 9 5900X", ping: null, rating_total: 0 }],
        _meta: { currentPage: 1, pageCount: 1, totalCount: 1 } });
    const pc = calls[0].result.items[0];
    assert.equal(pc.price, 32.5);
    assert.equal(pc.statusCode, 1);
    assert.equal(pc.status, "Онлайн");
    assert.equal(pc.region, "Москва");
    assert.equal(pc.rating, 0);
    assert.equal(pc.hardwareRating, null);
    assert.equal(pc.ping, null);
    assert.equal(calls[0].result.more, false);
});

test("game tiles prefer the full banner and retain a distinct safe fallback", () => {
    const {xhr, calls} = client().start("games", {mode:0});
    xhr.reply(200, {items:[
        {id:1, name:"Banner", url_image:"/header.jpg", url_capsule_image:"/small.jpg"},
        {id:2, name:"Small", url_image:"file:///invalid", url_capsule_image:"/small.jpg"},
        {id:3, name:"Same", url_image:"/header.jpg", url_capsule_image:"/header.jpg"}
    ], _meta:{currentPage:1,pageCount:1,totalCount:3}});
    const [banner, small, same] = calls[0].result.items;
    assert.equal(banner.image, "https://foghub.ru/header.jpg");
    assert.equal(banner.fallbackImage, "https://foghub.ru/small.jpg");
    assert.equal(small.image, banner.fallbackImage);
    assert.equal(small.fallbackImage, "");
    assert.equal(same.fallbackImage, "");
});

test("PC tags use FH microphone support, complete modes and the selected game's launcher only", () => {
    const api = client();
    const row = {id: 5, name:"10623X8", merchant:" Karahun ", microphone:true, streaming_microphone:true, virtual_display:true,
        resolution_text:"FHD|2K|4K", booking:{enabled:true,can_book:false},
        games:[{game_id:9,launcher_type:"Epic"}, {game_id:95,launcher_type:" Steam "}]};
    for (const id of [0, 95, 10]) {
        const {xhr,calls} = api.start("pcs", {id});
        assert.equal(xhr.url.searchParams.get("expand"), id ? "games" : null);
        assert.equal(xhr.url.searchParams.get("fields").includes("games.launcher_type"), !!id);
        xhr.reply(200, {items:[row,{id:6,microphone:true,streaming_microphone:false,resolution_text:"FULLHD"}],
            _meta:{currentPage:1,pageCount:1,totalCount:2}});
        const [pc, other] = calls[0].result.items;
        assert.ok(xhr.url.searchParams.get("fields").split(",").includes("merchant"));
        assert.equal(api.title(pc.name, pc.merchant), "10623X8 · Karahun");
        assert.equal(api.title(other.name, other.merchant), other.name);
        assert.equal(api.title(pc.name, "  "), pc.name);
        assert.equal(api.modes(pc), "FHD|2K|4K|*");
        assert.equal(api.modes(other), "FHD");
        assert.equal(pc.launcher, id === 95 ? "Steam" : "");
        assert.equal(pc.bookingEnabled, true);
        assert.equal(pc.microphone, true);
        assert.equal(other.microphone, false);
    }
});

test("library reads pc.games, including per-game launcher and optional artwork", () => {
    const { xhr, calls } = client().start("library", { id: 1010 });
    assert.equal(xhr.url.pathname, "/gamer/pc/view");
    assert.equal(xhr.url.searchParams.get("expand"), "games");
    xhr.reply(200, { result: "success", pc: { id: 1010, name: "1737X18", rating_hardware: 4.8, games: [
        { game_id: 1514, name: "Battlefield™ REDSEC", launcher_type: "Другой", url_image: "/images/game.jpg" },
        { game_id: 1513, name: "World of Warcraft: The War Within", url_image: null }
    ] } });
    assert.equal(calls[0].result.pc.id, 1010);
    assert.equal(calls[0].result.pc.hardwareRating, 4.8);
    assert.equal(calls[0].result.games[0].id, 1514);
    assert.equal(calls[0].result.games[0].launcher, "Другой");
    assert.equal(calls[0].result.games[0].image, "https://foghub.ru/images/game.jpg");
    assert.equal(calls[0].result.games[1].image, "");
});

test("library exposes the schedule only when booking is enabled, independent of write permission", () => {
    for (const [booking, enabled] of [[{enabled:true, can_book:false}, true], [{enabled:false}, false],
                                     [{enabled:"false"}, false], [undefined, false]]) {
        const request = client().start("library", {id: 93});
        request.xhr.reply(200, {result:"success", pc:{id:93, games:[], booking}});
        assert.equal(request.calls[0].result.pc.bookingEnabled, enabled);
    }
});

test("malformed and failed replies remain retryable and late abort replies stay silent", () => {
    const api = client();
    for (const [status, payload] of [[503, {}], [200, { result: "error" }], [200, { pc: { id: 1010 } }]]) {
        const request = api.start("library", { id: 1010 });
        request.xhr.reply(status, payload);
        assert.ok(request.calls[0].error);
    }
    const old = api.start("library", { id: 1010 });
    old.handle.abort();
    const fresh = api.start("library", { id: 1010 });
    const empty = { result: "success", pc: { id: 1010, name: "1737X18", games: [] } };
    fresh.xhr.reply(200, empty);
    old.xhr.reply(200, empty);
    assert.equal(old.calls.length, 0);
    assert.equal(fresh.calls.length, 1);
    assert.equal(fresh.calls[0].result.games.length, 0);
});

function pcPage(items, currentPage, pageCount, totalCount) {
    return { items, _meta: { currentPage, pageCount, totalCount } };
}

test("global catalog reads every page and derives the unfiltered region directory in provider order", () => {
    const api = client();
    const { xhr, calls } = api.start("pcCatalog", { query: " X18 " });
    assert.equal(xhr.url.searchParams.get("gameId"), null);
    assert.equal(xhr.url.searchParams.get("name"), "X18");
    assert.equal(xhr.url.searchParams.get("per-page"), "100");
    assert.equal(xhr.url.searchParams.get("region"), null);
    xhr.reply(200, pcPage([{ id: 21, region: 77, region_name: "" }, { id: 7, region: 0 }], 1, 2, 4));
    assert.equal(calls.length, 0);
    const next = api.latest;
    assert.equal(next.url.searchParams.get("page"), "2");
    next.reply(200, pcPage([{ id: 4, region: 54, region_name: "Новосибирская обл." },
                             { id: 50, region: 77, region_name: "Москва", ping: 0 }], 2, 2, 4));
    assert.equal(calls.length, 1);
    const { items, regions, more } = calls[0].result;
    assert.deepEqual(Array.from(items, pc => pc.id), [21, 7, 4, 50]);
    assert.equal(items[3].regionId, 77);
    assert.equal(items[3].ping, 4);
    assert.deepEqual(Array.from(regions, r => [r.id, r.name]), [[77, "Москва"], [54, "Новосибирская обл."]]);
    assert.equal(more, undefined);
});

test("a drifting provider scan retains observed ranks and reconciles membership in the original game/name scope", () => {
    const api = client();
    const scope = { id: 660, query: "am & d" };
    const { xhr, calls } = api.start("pcCatalog", scope);
    xhr.reply(200, pcPage([{ id: 11, region: 77 }, { id: 9, region: 1 }], 1, 2, 3));
    api.latest.reply(200, pcPage([{ id: 11 }], 2, 2, 3)); // id 11 moved into page 2.
    for (const [page, items] of [[1, [{ id: 5, region: 54 }, { id: 11, region: 77 }]],
                                 [2, [{ id: 18, region: 54 }]]]) {
        const url = api.latest.url.searchParams;
        assert.equal(url.get("page"), String(page));
        assert.equal(url.get("sort"), "id");
        assert.equal(url.get("gameId"), "660");
        assert.equal(url.get("name"), "am & d");
        assert.equal(url.get("per-page"), "100");
        api.latest.reply(200, pcPage(items, page, 2, 3));
    }
    assert.deepEqual(Array.from(calls[0].result.items, p => p.id), [11, 5, 18]);
    assert.deepEqual(Array.from(calls[0].result.regions, r => r.id), [77, 54]);
});

test("catalog abort silences subsequent pages and failed verification never publishes a partial population", () => {
    const api = client();
    const old = api.start("pcCatalog", { id: 0 });
    old.xhr.reply(200, pcPage([{ id: 2 }], 1, 2, 2));
    old.handle.abort();
    api.latest.reply(200, pcPage([{ id: 1 }], 2, 2, 2));
    assert.equal(old.calls.length, 0);
    const fresh = api.start("pcCatalog", {});
    fresh.xhr.reply(200, pcPage([{ id: 2 }, { id: 2 }], 1, 1, 2));
    api.latest.reply(200, pcPage([{ id: 2 }], 1, 2, 2));
    api.latest.reply(200, pcPage([{ id: 2 }], 2, 2, 2));
    assert.ok(fresh.calls[0].error);
    assert.equal(fresh.calls[0].result, undefined);
    const invalid = api.start("pcCatalog", { id: -1 });
    assert.ok(invalid.calls[0].error);
    assert.equal(invalid.xhr, null);
    const empty = api.start("pcCatalog", {});
    empty.xhr.reply(200, pcPage([], 1, 0, 0));
    assert.deepEqual(Array.from(empty.calls[0].result.items), []);
});

test("single-page PC request can scope a positive region together with the selected game", () => {
    const { xhr } = client().start("pcs", { id: 660, regionId: 77 });
    assert.equal(xhr.url.searchParams.get("region"), "77");
    assert.equal(xhr.url.searchParams.get("gameId"), "660");
});

test("a later page can supply the total when the first page omits it", () => {
    const api = client();
    const { xhr, calls } = api.start("pcCatalog", {});
    xhr.reply(200, pcPage([{ id: 8 }], 1, 2));
    api.latest.reply(200, pcPage([{ id: 3 }], 2, 2, 2));
    assert.deepEqual(Array.from(calls[0].result.items, p => p.id), [8, 3]);
});

test("local PC filters use inclusive bounds, unknown last, descending ratings, numeric ID ties and immutable input", () => {
    const api = client();
    const items = Object.freeze([
        { id: 30, regionId: 77, ping: 4, price: 42.5, rating: 5 },
        { id: 13, regionId: 77, ping: null, price: null, rating: null },
        { id: 10, regionId: 77, ping: 4, price: 42.5, rating: 5 },
        { id: 8, regionId: 54, ping: 12, price: 0, rating: 0 }
    ]);
    function select(filter) { return Array.from(api.filter(items, filter), row => row.id); }
    assert.deepEqual(select({}), [30, 13, 10, 8]);
    assert.deepEqual(select({ regionId: 77, maxPrice: 42.5, minRating: 5, maxPing: 4 }), [30, 10]);
    assert.deepEqual(select({ maxPrice: 0, minRating: 0 }), [8]);
    assert.deepEqual(select({ minRating: 0 }), [30, 10, 8]);
    assert.deepEqual(select({ maxPing: 0 }), []);
    assert.deepEqual(select({ order: "ping" }), [10, 30, 8, 13]);
    assert.deepEqual(select({ order: "price" }), [8, 10, 30, 13]);
    assert.deepEqual(select({ order: "rating" }), [10, 30, 8, 13]);
    assert.deepEqual(select({ order: "foghub" }), [30, 13, 10, 8]);
    assert.deepEqual(Array.from(api.filter([{ id: 13, price: null }, { id: 3 }], { order: "price" }),
                                p => p.id), [3, 13]);
});
