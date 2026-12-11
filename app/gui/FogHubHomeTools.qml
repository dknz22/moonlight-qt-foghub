import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3

RowLayout {
    id: bar
    property var account
    property alias catalogButton: catalog
    property alias accountButton: profile
    readonly property bool signedIn: !!account && account.state === "signedIn"
    readonly property string balance: signedIn ? qsTr("%1 ₽").arg((Number(account.balanceKopecks) / 100)
                                          .toLocaleString(Qt.locale(), 'f', account.balanceKopecks % 100 ? 2 : 0)) : ""
    signal tabRequested(int tab)
    spacing: width < 440 ? 4 : 12

    Row {
        visible: bar.width >= 580
        spacing: 8
        Image {
            anchors.verticalCenter: parent.verticalCenter
            width: 30; height: 30
            source: "../res/foghub.png"
            fillMode: Image.PreserveAspectFit
        }
        Text { text: "FogHub"; color: "white"; font.pixelSize: 20; font.weight: Font.DemiBold }
    }
    Rectangle {
        visible: bar.width >= 580
        implicitWidth: 1; implicitHeight: 26; color: "#50545C"
    }
    FogHubButton {
        id: catalog
        objectName: "homeCatalog"
        text: qsTr("FogHub catalog")
        implicitWidth: catalogContent.implicitWidth + 18
        contentItem: RowLayout {
            id: catalogContent
            spacing: 8
            Grid {
                Layout.alignment: Qt.AlignCenter
                columns: 2; spacing: 2
                Repeater {
                    model: 4
                    Rectangle { width: 7; height: 7; color: "transparent"; border.color: "#83EACE"; border.width: 1.5 }
                }
            }
            Text {
                visible: bar.width >= 440
                text: catalog.text; color: "#83EACE"; font.pixelSize: 16; font.weight: Font.DemiBold
            }
        }
        background: Rectangle {
            radius: 7; color: catalog.hovered ? "#33373F" : "transparent"
            border.width: catalog.activeFocus ? 2 : 0; border.color: "#83EACE"
        }
        ToolTip.visible: hovered && bar.width < 440
        ToolTip.text: text
        ToolTip.delay: 700
        KeyNavigation.right: profile
        onClicked: bar.tabRequested(0)
    }
    Item { Layout.fillWidth: true }
    FogHubButton {
        id: profile
        objectName: "homeAccount"
        text: bar.signedIn ? bar.account.userName + ", " + bar.balance :
              bar.account && bar.account.state === "restoring" ? qsTr("Profile") : qsTr("Sign in")
        implicitWidth: profileContent.implicitWidth + 24
        Layout.maximumWidth: Math.max(48, bar.width - catalog.width - 12)
        leftPadding: 12; rightPadding: 12
        contentItem: RowLayout {
            id: profileContent
            spacing: 9
            Image { Layout.preferredWidth: 20; Layout.preferredHeight: 20; source: "../res/foghub_profile_user.svg" }
            Text {
                Layout.maximumWidth: bar.width < 440 ? 70 : 180
                visible: bar.width >= 210 || !bar.signedIn
                text: bar.signedIn ? bar.account.userName : profile.text
                textFormat: Text.PlainText
                color: "white"; elide: Text.ElideRight; font.pixelSize: 15; font.weight: Font.DemiBold
            }
            Rectangle { visible: bar.signedIn && bar.width >= 210; implicitWidth: 1; implicitHeight: 18; color: "#567773" }
            Text {
                visible: bar.signedIn; text: bar.balance
                color: "#83EACE"; elide: Text.ElideRight; font.pixelSize: 15; font.weight: Font.DemiBold
            }
        }
        background: Rectangle {
            radius: 8; color: profile.hovered ? "#33373F" : "#202329"
            border.width: profile.activeFocus ? 2 : 1; border.color: profile.activeFocus ? "#83EACE" : "#50545C"
        }
        ToolTip.visible: hovered
        ToolTip.text: text
        ToolTip.delay: 700
        onClicked: bar.tabRequested(2)
    }
}
