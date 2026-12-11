import QtQuick 2.9

FogHubPage {
    id: page
    property var rentalAccount: null
    property bool keepListPosition: false
    signal rentalEnded(var endedSessionId, var endedPcId)

    Connections {
        target: page.rentalAccount
        function onRentalEnded(sessionId, pcId) { page.rentalEnded(sessionId, pcId) }
    }

    function rememberPosition(list, rows) {
        var index = list.currentIndex
        return { id: rows[index] ? rows[index].id : null, index: index, y: list.contentY }
    }

    function restorePosition(list, rows, position) {
        if (!position) return false
        var index = Math.min(position.index, rows.length - 1)
        for (var i = 0; i < rows.length; i++) {
            if (rows[i].id === position.id) {
                index = i
                break
            }
        }
        list.currentIndex = index
        list.forceLayout()
        list.contentY = position.y
        list.returnToBounds()
        return true
    }

    function computerName(session) {
        return session.pc_name || qsTr("PC %1").arg(session.pc_id)
    }

    function gameName(session) {
        return session.game_name || (session.game_id > 0 ? qsTr("Game %1").arg(session.game_id) : "")
    }

    function sessionStatus(session) {
        if (session.status === 1) return qsTr("Active")
        if (session.status === 2) return qsTr("Completed")
        return session.status_text || qsTr("Unknown")
    }

    function sessionCost(session) {
        var amount = session.income_gamer
        if (typeof amount !== "number") return ""
        return qsTr("%1 ₽").arg((amount / 100).toLocaleString(Qt.locale(), 'f', amount % 100 ? 2 : 0))
    }

    // FogHub supplies the operation's calendar day. Keep it even for timestamps with offsets.
    function operationDate(value, compact) {
        var raw = value || ""
        var match = /^(?:(\d{2})\.(\d{2})\.(\d{4})|(\d{4})-(\d{2})-(\d{2}))(?:[ T]((?:[01]\d|2[0-3]):[0-5]\d(?::[0-5]\d(?:\.\d+)?)?(?:Z|[+-]\d{2}:\d{2})?))?$/.exec(raw)
        if (match) {
            var year = Number(match[3] || match[4])
            var month = Number(match[2] || match[5]) - 1
            var day = Number(match[1] || match[6])
            var date = new Date(2000, 0, 1, 12)
            date.setFullYear(year, month, day)
            if (date.getMonth() === month && date.getDate() === day) {
                if (compact)
                    return { heading: Qt.formatDate(date, "dd.MM.yyyy"), time: (match[7] || "").slice(0, 5) }
                return { heading: date.toLocaleDateString(Qt.locale(), Locale.LongFormat), time: match[7] || "" }
            }
        }
        return { heading: qsTr("Unknown date"), time: raw }
    }

    function historyError(code) {
        switch (code) {
        case "forbidden": return accessDeniedMessage
        case "session": return qsTr("Your sign-in has expired. Sign in again to view your sessions.")
        case "network": return qsTr("Couldn’t reach FogHub. Check your connection and try again.")
        case "missing": return qsTr("This session is no longer available.")
        case "invalid": return qsTr("FogHub returned an unexpected response. Try again later.")
        case "service": return qsTr("FogHub is unavailable. Try again later.")
        default: return ""
        }
    }
}
