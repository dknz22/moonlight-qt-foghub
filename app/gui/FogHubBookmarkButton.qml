import QtQuick 2.9
import QtQuick.Controls 2.2

FogHubButton {
    property string pcName
    property var favorites: null
    property int pcId: 0
    property bool bookmarked: !!favorites && favorites.revision >= 0 && favorites.membership(pcId) === "yes"
    implicitWidth: 40
    implicitHeight: 40
    leadingIcon: bookmarked ? "../res/foghub_bookmark_saved.svg" : "../res/foghub_bookmark.svg"
    Accessible.name: qsTr("Bookmark for %1").arg(pcName)
    ToolTip.visible: hovered || activeFocus
    ToolTip.delay: 700
    ToolTip.text: Accessible.name
}
