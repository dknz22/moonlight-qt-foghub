import QtQuick 2.9

QtObject {
    objectName: "historyStub"
    property var suppliedRows: null
    property int pageLoads: 0
    property int detailLoads: 0
    property var lastFilters
    property bool deferLoads: false
    property int pendingPage: 0
    property var pendingDetail
    property var account
    property var rows: []
    property var computers: [{id: 17, name: "Library PC"}]
    property var games: [{id: 23, name: "Test game"}]
    property var detail: ({})
    property int currentPage: 0
    property int pageCount: 0
    property int totalCount: -1
    property bool listBusy: false
    property bool choicesBusy: false
    property bool detailBusy: false
    property string listError: ""
    property string choicesError: ""
    property string detailError: ""
    function loadPage(page, filters) {
        ++pageLoads
        lastFilters = filters
        pendingPage = page
        if (deferLoads) {
            listBusy = true
            return
        }
        finishPage()
    }
    function finishPage() {
        var page = pendingPage
        var filters = lastFilters
        if (suppliedRows !== null) {
            var matches = suppliedRows.filter(function(row) {
                return (!filters.status || row.status === filters.status) && (!filters.pc_id || row.pc_id === filters.pc_id)
            })
            totalCount = matches.length
            pageCount = Math.ceil(totalCount / 24)
            currentPage = Math.min(page, Math.max(1, pageCount))
            rows = matches.slice((currentPage - 1) * 24, currentPage * 24)
            listBusy = false
            return
        }
        currentPage = page
        pageCount = filters.pc_id ? 1 : 2
        totalCount = filters.pc_id ? 1 : 26
        var records = []
        var count = filters.pc_id ? 1 : page === 1 ? 24 : 2
        for (var i = 0; i < count; ++i) {
            records.push({id: 500 - ((page - 1) * 24 + i), pc_id: 17, pc_name: "Library PC",
                          game_id: 23, game_name: "Test game", status: 2, status_text: "Completed",
                          date_start: "06.12.2026 10:00:00", date_end: "06.12.2026 11:00:00",
                          income_gamer: 1200})
        }
        rows = records
        listBusy = false
    }
    function loadChoices() {}
    function loadDetail(id, pc) {
        ++detailLoads
        pendingDetail = {id: id, pc: pc}
        if (deferLoads) {
            detail = ({})
            detailBusy = true
            return
        }
        finishDetail()
    }
    function finishDetail() {
        var id = pendingDetail.id
        var pc = pendingDetail.pc
        var records = suppliedRows === null ? rows : suppliedRows
        for (var i = 0; i < records.length; ++i) {
            if (records[i].id === id && records[i].pc_id === pc) {
                detail = Object.assign({}, records[i])
                detailError = ""
                detailBusy = false
                return
            }
        }
        detailError = "missing"
        detailBusy = false
    }
}
