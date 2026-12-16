import QtQuick 2.9
import "FogHubApi.js" as Api

Item {
    id: title
    property string name
    property string merchant
    property int nameSize: 16
    property bool heading: false
    readonly property string text: Api.pcTitle(name, merchant)
    readonly property bool truncated: primary.truncated || secondary.truncated
    readonly property bool stacked: heading && merchant.length > 0 &&
                                    primary.implicitWidth + secondary.implicitWidth > width
    implicitWidth: primary.implicitWidth + secondary.implicitWidth
    implicitHeight: Math.max(primary.height, secondary.y + secondary.height)

    Text {
        id: primary
        width: Math.min(implicitWidth, title.width)
        text: title.name
        textFormat: Text.PlainText
        color: "#FFFFFF"
        font.pixelSize: title.nameSize
        font.weight: title.heading ? Font.Bold : Font.DemiBold
        wrapMode: title.heading ? Text.Wrap : Text.NoWrap
        elide: title.heading ? Text.ElideNone : Text.ElideRight
    }
    Text {
        id: secondary
        objectName: "pcMerchant"
        x: title.stacked ? 0 : primary.width
        y: title.stacked ? primary.height : primary.baselineOffset - baselineOffset
        width: Math.max(0, title.width - x)
        text: title.merchant ? " · " + title.merchant : ""
        textFormat: Text.PlainText
        color: "#BCBEC5"
        font.pixelSize: Math.round(title.nameSize * (title.heading ? 0.72 : 0.82))
        wrapMode: title.heading ? Text.Wrap : Text.NoWrap
        elide: title.heading ? Text.ElideNone : Text.ElideRight
    }
}
