import QtQuick 2.9
QtObject {
    readonly property bool available: true
    property bool armed: false
    property bool testing: false
    property int level: testing ? 50 : 0
    property string state: testing ? "test" : "off"
    property var devices: [{id:"test",name:"Test USB"}]
    property var options: ({device:"",gain:100,denoise:false,ptt:false,toggle:9,talk:8})
    function configure(key,value) {
        var next = Object.assign({}, options)
        next[key] = value
        options = next
    }
    function bind(terms,name) {}
    function test(start) { testing = start }
    function refresh() {}
}
