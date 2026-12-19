import QtQuick 2.9
ListModel {
    signal computerLost()
    function initialize(manager, computer, hidden, rental) {
        if (rental) append({name:"", appid:0, running:false, hidden:false, boxart:"", directLaunch:false})
        append({name:"Playnite", appid:42, running:false, hidden:false, boxart:"", directLaunch:false})
    }
}
