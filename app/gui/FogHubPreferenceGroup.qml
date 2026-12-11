import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Layouts 1.3

ColumnLayout {
    id: group
    property string title
    property var fields: []
    property var values: ({})
    property string errorField
    property string errorText
    property Item previousField
    property Item nextField
    property Item firstControl: null
    property Item lastControl: null
    signal edited(string key, bool value)
    signal focused(var item)
    spacing: 7

    function controlFor(key) {
        for (var i = 0; i < fields.length; ++i)
            if (fields[i].key === key) return switches.itemAt(i)
        return null
    }

    Text {
        Layout.fillWidth: true
        visible: !!group.title
        text: group.title
        font.pixelSize: 18
        font.weight: Font.DemiBold
        color: "#FFFFFF"
        wrapMode: Text.Wrap
    }
    Rectangle {
        Layout.fillWidth: true
        implicitHeight: rows.height
        radius: 10
        color: "#282B31"
        Column {
            id: rows
            width: parent.width
            Repeater {
                id: switches
                model: group.fields
                onItemAdded: function(index, item) {
                    if (index === 0) group.firstControl = item
                    if (index === group.fields.length - 1) group.lastControl = item
                }
                delegate: SwitchDelegate {
                    id: sw
                    readonly property string key: modelData.key
                    readonly property string message: group.errorField === key ? group.errorText : ""
                    objectName: "settings_" + key
                    width: rows.width
                    height: Math.max(50, caption.implicitHeight + 20)
                    leftPadding: 14
                    rightPadding: 65
                    checked: group.values[key] === true
                    text: modelData.label
                    hoverEnabled: true
                    Accessible.name: text
                    Accessible.description: message
                    onClicked: group.edited(key, checked)
                    Keys.onReturnPressed: group.edited(key, !checked)
                    Keys.onEnterPressed: group.edited(key, !checked)
                    KeyNavigation.up: index ? switches.itemAt(index - 1) : group.previousField
                    KeyNavigation.down: index + 1 < switches.count ? switches.itemAt(index + 1) : group.nextField
                    onActiveFocusChanged: if (activeFocus) group.focused(sw)
                    background: Rectangle {
                        radius: 8
                        color: sw.hovered ? "#33373F" : "transparent"
                        border.color: sw.message ? "#FF958D" : "#83EACE"
                        border.width: sw.activeFocus || sw.message ? 2 : 0
                        Rectangle {
                            anchors.bottom: parent.bottom
                            x: 14
                            width: parent.width - 28
                            height: 1
                            visible: index < switches.count - 1 && !sw.activeFocus
                            color: "#50545C"
                        }
                    }
                    indicator: Rectangle {
                        width: 40
                        height: 22
                        radius: 11
                        x: sw.width - width - 14
                        y: (sw.height - height) / 2
                        color: sw.checked ? "#83EACE" : "#50545C"
                        Rectangle {
                            width: 16; height: 16; radius: 8
                            x: sw.checked ? parent.width - width - 3 : 3
                            anchors.verticalCenter: parent.verticalCenter
                            color: "#FFFFFF"
                        }
                    }
                    contentItem: Item {
                        Column {
                            id: caption
                            width: parent.width
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 3
                            Text {
                                width: parent.width
                                text: sw.text
                                color: "#FFFFFF"
                                font.pixelSize: 16
                                wrapMode: Text.Wrap
                            }
                            Text {
                                visible: !!sw.message
                                width: parent.width
                                text: sw.message
                                color: "#FF958D"
                                font.pixelSize: 14
                                wrapMode: Text.Wrap
                            }
                        }
                    }
                }
            }
        }
    }
}
