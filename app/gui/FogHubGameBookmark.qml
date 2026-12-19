import QtQuick 2.9
import QtQuick.Controls 2.2

FogHubButton {
    id: bookmark
    property var sourceData
    property var game
    property bool compact: false
    readonly property bool saved: sourceData.isFavorite(game)
    readonly property bool pending: !!game && !!sourceData.gameAccount && sourceData.gameAccount.pendingGameFavorites.indexOf(game.id) >= 0
    readonly property string actionText: !sourceData.signedIn ? qsTr("Sign in to save games") :
                                     saved ? qsTr("Remove from favorites") : qsTr("Add to favorites")
    objectName: "gameBookmark" + (game ? game.id : "")
    text: pending ? qsTr("Saving…") : saved ? qsTr("In favorites") : qsTr("Add to favorites")
    Accessible.name: actionText + (game ? " · " + game.name : "")
    Accessible.checkable: true
    Accessible.checked: saved
    implicitWidth: compact ? 36 : label.implicitWidth + 64
    implicitHeight: compact ? 36 : 46
    focusPolicy: compact ? Qt.NoFocus : Qt.StrongFocus
    hoverEnabled: true
    ToolTip.visible: hovered && !pending
    ToolTip.text: actionText
    ToolTip.delay: 450
    background: Rectangle {
        radius: bookmark.compact ? 9 : 8
        color: bookmark.hovered ? "#39444A" : bookmark.saved ? "#10393F" :
               bookmark.compact ? "#E51B1D22" : "#282B31"
        border.width: bookmark.activeFocus ? 2 : 1
        border.color: bookmark.saved || bookmark.activeFocus ? "#83EACE" : "#50545C"
    }
    contentItem: Item {
        Row {
            anchors.centerIn: parent
            spacing: 8
            Image {
                width: 22; height: 22
                visible: !bookmark.pending
                anchors.verticalCenter: parent.verticalCenter
                source: bookmark.saved ? "../res/foghub_bookmark_saved.svg" : "../res/foghub_bookmark.svg"
            }
            Loader {
                width: 22; height: 22
                active: bookmark.pending
                visible: active
                anchors.verticalCenter: parent.verticalCenter
                sourceComponent: BusyIndicator {}
            }
            Text {
                id: label
                visible: !bookmark.compact
                text: bookmark.text
                font.pixelSize: 14
                font.weight: Font.DemiBold
                color: bookmark.saved ? "#83EACE" : "#FFFFFF"
            }
        }
    }
    onClicked: {
        if (!game || pending) return
        if (!sourceData.signedIn) {
            stackView.push("qrc:/gui/FogHubProfile.qml", {returnAfterSignIn: true})
            return
        }
        sourceData.favoriteError = 0
        sourceData.gameAccount.setGameFavorite(game.id, !saved)
    }
}
