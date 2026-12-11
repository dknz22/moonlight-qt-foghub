import QtQuick 2.9

QtObject {
    objectName: "bookingsStub"
    property var account
    property int pcId: 0
    property string pcName: "Schedule PC"
    property string state: "idle"
    property string error: ""
    property string errorField: ""
    property bool loaded: false
    property bool canCreate: true
    property int days: 3
    property int maxLength: 8
    property int penalty: 25
    property int delay: 10
    property string firstDate: "2026-12-09"
    property string lastDate: "2026-12-11"
    property var allRows: []
    readonly property var rows: allRows.slice(0, 1)
    property int loads: 0
    property int refreshes: 0
    property int cancels: 0
    property int saves: 0
    property int removes: 0
    property var target: 0
    property var request: ({})
    signal changed()
    signal saved(string action)
    function row(id, date, hour, length, own, status) {
        var dateEnd = new Date(Date.parse(date + "T00:00:00Z") + (hour + length) * 3600000).toISOString()
        return {id:id,pcId:17,startDate:date,startTime:("0"+hour).slice(-2)+":00",
                endDate:dateEnd.slice(0,10),endTime:dateEnd.slice(11,16),length:length,
                own:own,status:status,statusText:"",editable:own && status === 1}
    }
    function load(id) { pcId=id; loads++; fetch() }
    function fetch() {
        state="loading"; loaded=false; error=errorField=""; changed()
    }
    function respond() {
        allRows=[row(23,firstDate,12,2,false,1),row(51,firstDate,17,1,true,1),row(75,firstDate,23,2,true,1)]
        ready()
    }
    function ready() { loaded=true; state="ready"; error=errorField=""; changed() }
    function refresh() { refreshes++; fetch() }
    function startHourForDate(date) {
        return date === firstDate ? 10 : date > firstDate && date <= lastDate ? 0 : -1
    }
    function validSlot(date,hour,len) {
        var first=startHourForDate(date)
        return first>=0 && hour>=first && hour<=23 && len>0 && len<=maxLength
    }
    function slotAvailable(id,date,hour,len) {
        if (!loaded || !validSlot(date,hour,len)) return false
        var start=Date.parse(date+"T00:00:00Z")+hour*3600000, end=start+len*3600000
        return !allRows.some(function(b){return b.id!==id &&
            start<Date.parse(b.endDate+"T"+(b.endStamp ? b.endStamp.slice(-8) : b.endTime+":00")+"Z") &&
            end>Date.parse(b.startDate+"T"+(b.startStamp ? b.startStamp.slice(-8) : b.startTime+":00")+"Z")})
    }
    function beginEdit(id) {
        if (state!=="ready" || (id && !allRows.some(function(b){return b.id===id && b.editable}))) return false
        target=id; error=errorField=""; changed(); return true
    }
    function save(id,date,hour,len) {
        if (state!=="ready") return
        saves++; request={id:id,date:date,hour:hour,length:len}; state="checking"; changed()
    }
    function remove(id) {
        if (state!=="ready") return
        removes++; request={id:id}; state="checking"; changed()
    }
    function finish(action) {
        var result=allRows.filter(function(b){return b.id!==request.id})
        if (action!=="removed") result.push(row(request.id || 100,request.date,request.hour,request.length,true,1))
        allRows=result; ready(); saved(action)
    }
    function cancel() { cancels++; pcId=0; loaded=false; state="idle"; changed() }
}
