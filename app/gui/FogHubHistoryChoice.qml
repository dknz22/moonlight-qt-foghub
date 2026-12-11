import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Layouts 1.3

ColumnLayout {
    id: field
    property string label
    property string missingName
    property var choices: []
    property real selectedId: 0
    property alias control: combo
    signal opened()
    signal focused()
    spacing: 4

    readonly property var options: {
        var result = []
        for (var i = 0; choices && i < choices.length; i++) {
            var item = choices[i]
            result.push({id: item.id, name: (item.name || "").trim() || missingName.arg(item.id)})
        }
        if (missingName) {
            if (selectedId && indexOfId(result, selectedId) < 0)
                result.push({id: selectedId, name: missingName.arg(selectedId)})
            result.sort(function(a, b) { return a.name.localeCompare(b.name) || a.id - b.id })
        }
        result.unshift({id: 0, name: qsTr("Any")})
        return result
    }

    function indexOfId(rows, value) {
        for (var i = 0; i < rows.length; i++)
            if (Number(rows[i].id) === value) return i
        return -1
    }

    Text {
        Layout.fillWidth: true
        text: field.label
        font.pixelSize: 14
        color: "#BCBEC5"
        wrapMode: Text.Wrap
    }
    ComboBox {
        id: combo
        Layout.fillWidth: true
        Layout.preferredHeight: 44
        model: field.options
        textRole: "name"
        currentIndex: field.indexOfId(field.options, field.selectedId)
        readonly property bool popupVisible: popup.visible
        onPopupVisibleChanged: if (popupVisible) field.opened()
        Accessible.name: field.label + " · " + displayText
        onActivated: field.selectedId = Number(field.options[currentIndex].id)
        onActiveFocusChanged: if (activeFocus) field.focused()
        background: Rectangle {
            radius: 8
            color: "#282B31"
            border.width: combo.activeFocus ? 2 : 1
            border.color: combo.activeFocus ? "#83EACE" : "#50545C"
        }
    }
}
