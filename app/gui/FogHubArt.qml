import QtQuick 2.9

Rectangle {
    id: artwork
    property url artworkUrl
    property url fallbackUrl
    property alias fillMode: cover.fillMode
    property bool useFallback: false
    onArtworkUrlChanged: useFallback = false
    onFallbackUrlChanged: useFallback = false
    color: "#30343B"
    clip: true
    Image {
        anchors.centerIn: parent
        width: Math.min(38, artwork.width / 3)
        height: width
        source: "../res/ic_videogame_asset_white_48px.svg"
        opacity: 0.3
        visible: cover.status !== Image.Ready
    }
    Image {
        id: cover
        anchors.fill: parent
        objectName: "artworkImage"
        source: artwork.useFallback ? artwork.fallbackUrl : artwork.artworkUrl
        onStatusChanged: {
            if (status === Image.Error && !artwork.useFallback && artwork.fallbackUrl.toString())
                artwork.useFallback = true
        }
        asynchronous: true
        fillMode: Image.PreserveAspectCrop
        sourceSize.width: Math.max(160, Math.min(1200, Math.ceil(artwork.width / 80) * 80))
    }
}
