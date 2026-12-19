import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3

RowLayout {
    id: bar
    property var account
    // Keep the existing FogHub page indices. Home is the root of the stack.
    property int currentTab: -1
    property Item pages
    readonly property Item homeButton: tabs.homeButton
    readonly property Item currentButton: tabs.currentButton
    readonly property bool compact: width < 735
    readonly property bool iconsOnly: width < 400
    readonly property bool showName: width >= 480 || (iconsOnly && width >= 330)
    readonly property bool showBalance: width >= 265
    property alias accountButton: profile
    readonly property bool signedIn: !!account && account.state === "signedIn"
    readonly property string balance: signedIn ? qsTr("%1 ₽").arg((Number(account.balanceKopecks) / 100)
                                          .toLocaleString(Qt.locale(), 'f', account.balanceKopecks % 100 ? 2 : 0)) : ""
    signal tabRequested(int tab)
    spacing: compact ? 4 : 12

    // An externally owned StackView item survives pop(), including its loaded
    // lists, search fields, scroll positions and keyboard selection.
    Component {
        id: sections
        FogHubTabs {
            onToolbarRequested: if (bar.currentButton) bar.currentButton.forceActiveFocus(Qt.TabFocusReason)
        }
    }

    function navigate(view, tab) {
        if (view.busy) return
        if (tab === -1) {
            if (view.depth > 1) view.pop(null)
            return
        }
        if (!pages) pages = sections.createObject(view, {currentTab: tab})
        if (!pages) return
        pages.currentTab = tab
        if (view.currentItem === pages) {
            if (pages.entryFocus) pages.entryFocus.forceActiveFocus(Qt.TabFocusReason)
        } else if (pages.StackView.view === view) {
            view.pop(pages)
        } else {
            view.push(pages)
        }
    }

    Row {
        visible: bar.width >= 500
        spacing: 8
        Image {
            anchors.verticalCenter: parent.verticalCenter
            width: 30; height: 30
            source: "../res/foghub.png"
            fillMode: Image.PreserveAspectFit
        }
        Text { visible: bar.width >= 860; text: "FogHub"; color: "white"; font.pixelSize: 20; font.weight: Font.DemiBold }
    }
    Rectangle {
        visible: bar.width >= 860
        implicitWidth: 1; implicitHeight: 26; color: "#50545C"
    }
    FogHubTabBar {
        id: tabs
        currentTab: bar.currentTab
        compact: bar.compact
        iconsOnly: bar.iconsOnly
        accountButton: profile
        onTabRequested: function(tab) { bar.tabRequested(tab) }
    }
    Item { Layout.fillWidth: true }
    FogHubButton {
        id: profile
        objectName: "homeAccount"
        text: bar.signedIn ? bar.account.userName + ", " + bar.balance :
              bar.account && bar.account.state === "restoring" ? qsTr("Profile") : qsTr("Sign in")
        implicitWidth: profileContent.implicitWidth + 24
        Layout.maximumWidth: Math.max(44, bar.width - tabs.width - (bar.width >= 860 ? 180 : bar.width >= 500 ? 66 : 12))
        leftPadding: 12; rightPadding: 12
        contentItem: RowLayout {
            id: profileContent
            spacing: 9
            Image { Layout.preferredWidth: 20; Layout.preferredHeight: 20; source: "../res/foghub_profile_user.svg" }
            Text {
                Layout.maximumWidth: bar.compact ? 80 : 180
                Layout.minimumWidth: 0
                visible: bar.signedIn ? bar.showName : bar.showBalance
                text: bar.signedIn ? bar.account.userName : profile.text
                textFormat: Text.PlainText
                color: "white"; elide: Text.ElideRight; font.pixelSize: 15; font.weight: Font.DemiBold
            }
            Rectangle { visible: bar.signedIn && bar.showName; implicitWidth: 1; implicitHeight: 18; color: "#567773" }
            Text {
                visible: bar.signedIn && bar.showBalance; text: bar.balance
                Layout.minimumWidth: implicitWidth
                color: "#83EACE"; elide: Text.ElideRight; font.pixelSize: 15; font.weight: Font.DemiBold
            }
        }
        background: Rectangle {
            radius: 8; color: bar.currentTab === 2 ? "#193B3E" : profile.hovered ? "#33373F" : "#202329"
            border.width: profile.activeFocus ? 2 : 1; border.color: profile.activeFocus || bar.currentTab === 2 ? "#83EACE" : "#50545C"
        }
        ToolTip.visible: hovered
        ToolTip.text: text
        ToolTip.delay: 700
        Keys.onLeftPressed: tabs.computersButton.forceActiveFocus(Qt.TabFocusReason)
        onClicked: bar.tabRequested(2)
    }
}
