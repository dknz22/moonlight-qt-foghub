import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Layouts 1.3

FogHubPage {
    id: page
    objectName: qsTr("About")
    property bool linkFailed: false
    property Item firstRepository: null
    entryFocus: firstRepository

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: page.gutter
        anchors.rightMargin: page.gutter
        anchors.bottomMargin: 14
        spacing: 10
        Flickable {
            id: scroll
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentWidth: width
            contentHeight: form.y + form.height + 8
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}
            function reveal(control) {
                var top = control.mapToItem(contentItem, 0, 0).y
                if (top < contentY) contentY = Math.max(0, top - 4)
                else if (top + control.height > contentY + height)
                    contentY = Math.max(0, Math.min(contentHeight - height, top + control.height + 4 - height))
            }
            ColumnLayout {
                id: form
                width: Math.min(660, scroll.width - (scroll.contentHeight > scroll.height ? 8 : 0))
                anchors.horizontalCenter: parent.horizontalCenter
                y: Math.min(page.gutter, 26)
                spacing: 10
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 14
                    Image {
                        Layout.preferredWidth: 48
                        Layout.preferredHeight: 48
                        fillMode: Image.PreserveAspectFit
                        source: "../res/foghub.png"
                    }
                    Text {
                        Layout.fillWidth: true
                        text: "FogHub Cloud Play"
                        color: "#FFFFFF"
                        font.pixelSize: page.width < 600 ? 24 : 30
                        font.weight: Font.Bold
                        wrapMode: Text.Wrap
                    }
                }
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Browse cloud PCs and games on FogHub and stream with Moonlight.")
                    color: "#D6D8DC"
                    font.pixelSize: 16
                    wrapMode: Text.Wrap
                }
                Text {
                    Layout.fillWidth: true
                    Layout.topMargin: 14
                    text: "GitHub"
                    color: "#83EACE"
                    font.pixelSize: 18
                    font.weight: Font.DemiBold
                }
                Repeater {
                    id: repositories
                    model: [{label:qsTr("Original Moonlight"), repo:"moonlight-stream/moonlight-qt"},
                            {label:qsTr("FogHub edition"), repo:"dknz22/moonlight-qt-foghub"}]
                    onItemAdded: function(index, item) { if (index === 0) page.firstRepository = item }
                    delegate: AbstractButton {
                        id: link
                        objectName: index === 0 ? "aboutUpstream" : "aboutFork"
                        Layout.fillWidth: true
                        implicitHeight: Math.max(62, captions.implicitHeight + 20)
                        activeFocusOnTab: true
                        hoverEnabled: true
                        Accessible.role: Accessible.Link
                        Accessible.name: modelData.label + ", " + modelData.repo
                        Accessible.description: qsTr("Open on GitHub in your browser")
                        onActiveFocusChanged: if (activeFocus) scroll.reveal(link)
                        onClicked: page.linkFailed = !Qt.openUrlExternally("https://github.com/" + modelData.repo)
                        Keys.onReturnPressed: clicked()
                        Keys.onEnterPressed: clicked()
                        KeyNavigation.up: index ? repositories.itemAt(index - 1) : null
                        KeyNavigation.down: index + 1 < repositories.count ? repositories.itemAt(index + 1) : null
                        background: Rectangle {
                            radius: 8
                            color: link.hovered ? "#33373F" : "#282B31"
                            border.color: "#83EACE"
                            border.width: link.activeFocus ? 2 : 0
                        }
                        contentItem: RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 14
                            anchors.rightMargin: 14
                            spacing: 10
                            ColumnLayout {
                                id: captions
                                Layout.fillWidth: true
                                spacing: 2
                                Text {
                                    Layout.fillWidth: true
                                    text: modelData.label
                                    color: "#FFFFFF"
                                    font.pixelSize: 17
                                    font.weight: Font.DemiBold
                                    wrapMode: Text.Wrap
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: modelData.repo
                                    color: "#BCBEC5"
                                    font.pixelSize: 14
                                    wrapMode: Text.WrapAnywhere
                                }
                            }
                            Text { text: "↗"; color: "#83EACE"; font.pixelSize: 23; Accessible.ignored: true }
                        }
                    }
                }
                Text {
                    objectName: "aboutLinkError"
                    Layout.fillWidth: true
                    visible: page.linkFailed
                    text: qsTr("Couldn’t open the link in your browser.")
                    color: "#FF958D"
                    font.pixelSize: 15
                    wrapMode: Text.Wrap
                }
            }
        }
        Text {
            objectName: "aboutVersion"
            Layout.fillWidth: true
            visible: !!Qt.application.version
            text: qsTr("Version %1").arg(Qt.application.version)
            color: "#BCBEC5"
            horizontalAlignment: Text.AlignHCenter
            font.pixelSize: 14
            wrapMode: Text.Wrap
        }
    }
}
