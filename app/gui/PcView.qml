import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3
import QtQuick.Window 2.2

import ComputerModel 1.0
import FogHubAccount 1.0 as FogHub

import ComputerManager 1.0
import StreamingPreferences 1.0
import SystemProperties 1.0

FocusScope {
    id: page
    property ComputerModel computerModel: createModel()
    // Keep hardware and game counts when delegates scroll out of view.
    property var knownSpecs: ({})
    readonly property int gutter: width < 600 ? 16 : width < 1100 ? 28 : 40
    objectName: qsTr("My computers")
    signal addPcRequested()
    signal toolbarRequested()

    function focusComputers() {
        (pcGrid.count ? pcGrid : addButton).forceActiveFocus(Qt.TabFocusReason)
    }

    // Note: Any initialization done here that is critical for streaming must
    // also be done in CliStartStreamSegue.qml, since this code does not run
    // for command-line initiated streams.
    StackView.onActivated: {
        if (computerModel.refreshFogHubBindings) computerModel.refreshFogHubBindings()
        // Setup signals on CM
        ComputerManager.computerAddCompleted.connect(addComplete)
        if (!pcGrid.count) addButton.forceActiveFocus(Qt.TabFocusReason)
    }

    StackView.onDeactivating: {
        ComputerManager.computerAddCompleted.disconnect(addComplete)
    }

    function pairingComplete(error)
    {
        // Close the PIN dialog
        pairDialog.close()

        // Display a failed dialog if we got an error
        if (error !== undefined) {
            errorDialog.text = error
            errorDialog.helpText = ""
            errorDialog.open()
        }
    }

    function addComplete(success, detectedPortBlocking)
    {
        if (!success) {
            errorDialog.text = qsTr("Unable to connect to the specified PC.")

            if (detectedPortBlocking) {
                errorDialog.text += "\n\n" + qsTr("This PC's Internet connection is blocking Moonlight. Streaming over the Internet may not work while connected to this network.")
            }
            else {
                errorDialog.helpText = qsTr("Click the Help button for possible solutions.")
            }

            errorDialog.open()
        }
    }

    function createModel()
    {
        var model = Qt.createQmlObject('import ComputerModel 1.0; ComputerModel {}', page, '')
        model.initialize(ComputerManager)
        model.pairingCompleted.connect(pairingComplete)
        model.connectionTestCompleted.connect(testConnectionDialog.connectionTestComplete)
        return model
    }

    Rectangle { anchors.fill: parent; color: "#181B20" }

    RowLayout {
        id: heading
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: page.gutter
        anchors.rightMargin: page.gutter
        anchors.topMargin: page.width < 600 ? 18 : 28
        spacing: 12
        Text {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: page.objectName
            font.pixelSize: page.width < 600 ? 24 : 32
            font.weight: Font.Bold
            color: "#FFFFFF"
            wrapMode: Text.Wrap
        }
        FogHubButton {
            id: addButton
            objectName: "homeAddPc"
            text: qsTr("Add PC")
            accent: true
            leadingIcon: "../res/foghub_add_pc.svg"
            onClicked: page.addPcRequested()
            Keys.onUpPressed: page.toolbarRequested()
            Keys.onDownPressed: (pcGrid.count ? pcGrid : cloudButton).forceActiveFocus(Qt.TabFocusReason)
        }
    }

    ColumnLayout {
        anchors.centerIn: pcGrid
        width: Math.min(pcGrid.width, 500)
        spacing: 12
        visible: pcGrid.count === 0
        BusyIndicator {
            Layout.alignment: Qt.AlignHCenter
            visible: StreamingPreferences.enableMdns
            running: visible
        }
        Text {
            Layout.fillWidth: true
            text: StreamingPreferences.enableMdns ? qsTr("Searching for compatible hosts on your local network...")
                                                  : qsTr("Automatic PC discovery is disabled. Add your PC manually.")
            color: "#BCBEC5"
            font.pixelSize: 16
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
        }
        FogHubButton {
            id: cloudButton
            Layout.alignment: Qt.AlignHCenter
            text: qsTr("Choose a cloud PC")
            onClicked: stackView.push("qrc:/gui/FogHubTabs.qml", {currentTab: 1})
            KeyNavigation.up: addButton
        }
    }

    GridView {
        id: pcGrid
        objectName: "homePcGrid"
        anchors.top: heading.bottom
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: page.gutter
        anchors.rightMargin: page.gutter
        anchors.topMargin: page.width < 600 ? 18 : 30
        clip: true
        visible: count > 0
        focus: true
        activeFocusOnTab: true
        boundsBehavior: Flickable.StopAtBounds
        readonly property int gap: page.width < 600 ? 12 : 20
        readonly property int columns: Math.max(1, Math.floor((width + gap) / (240 + gap)))
        cellWidth: Math.min(328, Math.floor(width / columns))
        readonly property int baseHeight: Math.round(tileWidth * 0.30) + 168
        readonly property int footerHeight: Array.prototype.reduce.call(contentItem.children, function(maximum, child) {
            return Math.max(maximum, child.rentalHeight || 0)
        }, 0)
        cellHeight: baseHeight + footerHeight + gap
        readonly property int tileWidth: Math.max(1, cellWidth - (columns > 1 ? gap : 0))
        model: page.computerModel
        ScrollBar.vertical: ScrollBar {}

        delegate: NavigableItemDelegate {
            id: tile
            readonly property int rowIndex: index
            width: pcGrid.tileWidth
            readonly property int rentalHeight: rental.item && rental.item.implicitHeight ? rental.item.implicitHeight + 12 : 0
            height: pcGrid.baseHeight + rentalHeight
            grid: pcGrid
            hoverEnabled: true
            padding: 0
            property alias pcContextMenu: pcContextMenuLoader.item
            readonly property string status: model.statusUnknown ? qsTr("Checking status…") :
                    !model.online ? qsTr("Offline") : !model.paired ? qsTr("Pairing required") : qsTr("Online")
            readonly property int cloudId: Number(model.fogHubPcId) || 0
            readonly property bool loadStats: page.visible && cloudId > 0
            readonly property var specs: stats.value || page.knownSpecs[cloudId] || ({})
            readonly property var ping: stats.value && !stats.failed ? stats.value.ping : null
            readonly property string pingText: ping === null ? "—" : qsTr("%1 ms").arg(ping)
            readonly property var specRows: [
                { label: qsTr("Graphics card"), value: specs.gpu || "—" },
                { label: qsTr("Processor"), value: specs.cpu || "—" },
                { label: qsTr("Installed games"), value: specs.games != null ? String(specs.games) : "—" }
            ]
            Accessible.name: model.name + ", " + status + ", " + qsTr("Ping according to FogHub") + " " + pingText
                             + ", " + specRows.map(function(row) { return row.label + " " + row.value }).join(", ")
            FogHubData {
                id: stats
                kind: "pcCard"
                property int requestedId: tile.loadStats ? tile.cloudId : 0
                function loadCard() {
                    if (requestedId) start({ id: requestedId })
                    else clear()
                }
                onRequestedIdChanged: loadCard()
                Component.onCompleted: { if (requestedId && !options) loadCard() }
                onValueChanged: {
                    if (value) page.knownSpecs[value.id] = { gpu: value.gpu, cpu: value.cpu, games: value.games }
                }
            }
            Timer {
                interval: 60000
                repeat: true
                running: tile.loadStats
                onTriggered: { if (!stats.busy) stats.refresh() }
            }
            background: Rectangle {
                radius: 10
                color: tile.hovered ? "#30353C" : "#25292F"
                border.width: tile.highlighted ? 2 : 1
                border.color: tile.highlighted ? "#83EACE" : "#454B53"
            }
            contentItem: Item {
                Image {
                    id: pcArt
                    x: 2; y: 2; width: parent.width - 4
                    height: Math.round(pcGrid.tileWidth * 0.30)
                    source: "../res/foghub_workstation.svg"
                    fillMode: Image.PreserveAspectFit
                    sourceSize.width: Math.max(1, Math.round(width * Screen.devicePixelRatio))
                }
                Rectangle { anchors.top: pcArt.bottom; x: 2; width: parent.width - 4; height: 1; color: "#343940" }
                Text {
                    id: pcNameText
                    x: 18; anchors.top: pcArt.bottom; anchors.topMargin: 12
                    width: parent.width - 36
                    text: model.name
                    textFormat: Text.PlainText
                    color: "white"; font.pixelSize: 20; font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }
                RowLayout {
                    id: statusRow
                    x: pcNameText.x; width: pcNameText.width
                    anchors.top: pcNameText.bottom; anchors.topMargin: 4; spacing: 6
                    Rectangle {
                        implicitWidth: 9; implicitHeight: 9; radius: 5
                        color: model.statusUnknown || !model.online ? "#989EA6" : !model.paired ? "#F8BF55" : "#83EACE"
                    }
                    Text {
                        Layout.fillWidth: true; Layout.minimumWidth: 0
                        text: tile.status; color: "#BCBEC5"; font.pixelSize: 14; elide: Text.ElideRight
                    }
                    MouseArea {
                        id: pingHover
                        implicitWidth: pingContent.implicitWidth
                        implicitHeight: pingContent.implicitHeight
                        acceptedButtons: Qt.NoButton
                        hoverEnabled: true
                        Row {
                            id: pingContent
                            spacing: 5
                            Row {
                                height: 10; spacing: 2; anchors.verticalCenter: parent.verticalCenter
                                Repeater {
                                    model: 3
                                    Rectangle {
                                        width: 3; height: 4 + index * 3; radius: 1
                                        anchors.bottom: parent.bottom
                                        color: tile.ping === null ? "#777E85" : "#83EACE"
                                    }
                                }
                            }
                            Text { text: tile.pingText; color: "#C9D0D3"; font.pixelSize: 14 }
                        }
                        ToolTip.text: qsTr("Ping according to FogHub")
                        ToolTip.visible: pingHover.containsMouse
                        ToolTip.delay: 350
                    }
                }
                Rectangle {
                    id: specDivider
                    x: pcNameText.x; width: pcNameText.width; height: 1; color: "#3A4047"
                    anchors.top: statusRow.bottom; anchors.topMargin: 10
                }
                Column {
                    x: pcNameText.x; width: pcNameText.width
                    anchors.top: specDivider.bottom; anchors.topMargin: 8; spacing: 4
                    Repeater {
                        model: tile.specRows
                        RowLayout {
                            width: parent.width; spacing: 8
                            Text { text: modelData.label; color: "#AEB5BC"; font.pixelSize: 13 }
                            Text {
                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                text: modelData.value; textFormat: Text.PlainText
                                color: "#F0F2F3"; font.pixelSize: 14; horizontalAlignment: Text.AlignRight
                                elide: Text.ElideRight
                                ToolTip.visible: truncated && specHover.containsMouse
                                ToolTip.text: text
                                MouseArea { id: specHover; anchors.fill: parent; acceptedButtons: Qt.NoButton; hoverEnabled: true }
                            }
                        }
                    }
                }
            }
            Loader {
                id: rental
                x: 16; y: pcGrid.baseHeight - 2; width: tile.width - 32
                active: tile.cloudId > 0 && page.StackView.status === StackView.Active &&
                        FogHub.FogHubAccount.state === "signedIn"
                sourceComponent: FogHubHomeRental {
                    pcId: tile.cloudId
                    tile: rental.parent
                    account: FogHub.FogHubAccount
                    onSelected: function(action, sessionId) {
                        pcGrid.currentIndex = index
                        pcGrid.forceActiveFocus(Qt.OtherFocusReason)
                        stackView.push("qrc:/gui/FogHubRentalTerms.qml", {account: account, pcId: pcId,
                                       pcName: model.name, expectedSessionId: sessionId, homeAction: action})
                    }
                }
            }
            downTarget: rental.item ? rental.item.firstButton : null
            Keys.onUpPressed: {
                if (index < pcGrid.columns) addButton.forceActiveFocus(Qt.TabFocusReason)
                else pcGrid.moveCurrentIndexUp()
            }

            // Display a tooltip with the full name if it's truncated
            ToolTip.text: model.name
            ToolTip.delay: 1000
            ToolTip.timeout: 5000
            ToolTip.visible: (hovered || highlighted) && pcNameText.truncated

            Loader {
                id: pcContextMenuLoader
                asynchronous: true
                sourceComponent: NavigableMenu {
                    id: pcContextMenu
                    initiator: pcContextMenuLoader.parent
                    MenuItem {
                        text: qsTr("PC Status: %1").arg(model.online ? qsTr("Online") : qsTr("Offline"))
                        font.bold: true
                        enabled: false
                    }
                    NavigableMenuItem {
                        text: qsTr("View All Apps")
                        onTriggered: {
                            var component = Qt.createComponent("AppView.qml")
                            var appView = component.createObject(stackView, {"computerIndex": index, "objectName": model.name, "showHiddenGames": true})
                            stackView.push(appView)
                        }
                        visible: model.online && model.paired
                    }
                    NavigableMenuItem {
                        text: qsTr("Wake PC")
                        onTriggered: computerModel.wakeComputer(index)
                        visible: !model.online && model.wakeable
                    }
                    NavigableMenuItem {
                        text: qsTr("Test Network")
                        onTriggered: {
                            computerModel.testConnectionForComputer(index)
                            testConnectionDialog.open()
                        }
                    }

                    NavigableMenuItem {
                        text: qsTr("Rename PC")
                        onTriggered: {
                            renamePcDialog.pcIndex = index
                            renamePcDialog.originalName = model.name
                            renamePcDialog.open()
                        }
                    }
                    NavigableMenuItem {
                        text: qsTr("Delete PC")
                        onTriggered: {
                            deletePcDialog.pcIndex = index
                            deletePcDialog.pcName = model.name
                            deletePcDialog.open()
                        }
                    }
                    NavigableMenuItem {
                        text: qsTr("View Details")
                        onTriggered: {
                            showPcDetailsDialog.pcDetails = model.details
                            showPcDetailsDialog.open()
                        }
                    }
                }
            }

            onClicked: {
                pcGrid.currentIndex = index
                pcGrid.forceActiveFocus(Qt.OtherFocusReason)
                if (model.online) {
                    if (!model.serverSupported) {
                        errorDialog.text = qsTr("The version of GeForce Experience on %1 is not supported by this build of Moonlight. You must update Moonlight to stream from %1.").arg(model.name)
                        errorDialog.helpText = ""
                        errorDialog.open()
                    }
                    else if (model.paired) {
                        // go to game view
                        var component = Qt.createComponent("AppView.qml")
                        var appView = component.createObject(stackView, {"computerIndex": index, "objectName": model.name})
                        stackView.push(appView)
                    }
                    else {
                        var pin = computerModel.generatePinString()

                        // Kick off pairing in the background
                        computerModel.pairComputer(index, pin)

                        // Display the pairing dialog
                        pairDialog.pin = pin
                        pairDialog.open()
                    }
                } else if (!model.online) {
                    // Using open() here because it may be activated by keyboard
                    pcContextMenu.open()
                }
            }

            onPressAndHold: {
                // popup() ensures the menu appears under the mouse cursor
                if (pcContextMenu.popup) {
                    pcContextMenu.popup()
                }
                else {
                    // Qt 5.9 doesn't have popup()
                    pcContextMenu.open()
                }
            }

            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.RightButton;
                onClicked: {
                    parent.pressAndHold()
                }
            }

            Keys.onMenuPressed: {
                // We must use open() here so the menu is positioned on
                // the ItemDelegate and not where the mouse cursor is
                pcContextMenu.open()
            }

            Keys.onDeletePressed: {
                deletePcDialog.pcIndex = index
                deletePcDialog.pcName = model.name
                deletePcDialog.open()
            }
        }
    }

    ErrorMessageDialog {
        id: errorDialog

        // Using Setup-Guide here instead of Troubleshooting because it's likely that users
        // will arrive here by forgetting to enable GameStream or not forwarding ports.
        helpUrl: "https://github.com/moonlight-stream/moonlight-docs/wiki/Setup-Guide"
    }

    NavigableMessageDialog {
        id: pairDialog
        closePolicy: Popup.CloseOnEscape

        // don't allow edits to the rest of the window while open
        property string pin : "0000"
        text:qsTr("Please enter %1 on your host PC. This dialog will close when pairing is completed.").arg(pin)+"\n\n"+
             qsTr("If your host PC is running Sunshine, navigate to the Sunshine web UI to enter the PIN.")
        standardButtons: Dialog.Cancel
        onRejected: {
            // FIXME: We should interrupt pairing here
        }
    }

    NavigableMessageDialog {
        id: deletePcDialog
        // don't allow edits to the rest of the window while open
        property int pcIndex : -1
        property string pcName : ""
        text: qsTr("Are you sure you want to remove '%1'?").arg(pcName)
        standardButtons: Dialog.Yes | Dialog.No

        onAccepted: {
            computerModel.deleteComputer(pcIndex)
        }
    }

    NavigableMessageDialog {
        id: testConnectionDialog
        closePolicy: Popup.CloseOnEscape
        standardButtons: Dialog.Ok

        onAboutToShow: {
            testConnectionDialog.text = qsTr("Moonlight is testing your network connection to determine if any required ports are blocked.") + "\n\n" + qsTr("This may take a few seconds…")
            showSpinner = true
        }

        function connectionTestComplete(result, blockedPorts)
        {
            if (result === -1) {
                text = qsTr("The network test could not be performed because none of Moonlight's connection testing servers were reachable from this PC. Check your Internet connection or try again later.")
                imageSrc = "qrc:/res/baseline-warning-24px.svg"
            }
            else if (result === 0) {
                text = qsTr("This network does not appear to be blocking Moonlight. If you still have trouble connecting, check your PC's firewall settings.") + "\n\n" + qsTr("If you are trying to stream over the Internet, install the Moonlight Internet Hosting Tool on your gaming PC and run the included Internet Streaming Tester to check your gaming PC's Internet connection.")
                imageSrc = "qrc:/res/baseline-check_circle_outline-24px.svg"
            }
            else {
                text = qsTr("Your PC's current network connection seems to be blocking Moonlight. Streaming over the Internet may not work while connected to this network.") + "\n\n" + qsTr("The following network ports were blocked:") + "\n"
                text += blockedPorts
                imageSrc = "qrc:/res/baseline-error_outline-24px.svg"
            }

            // Stop showing the spinner and show the image instead
            showSpinner = false
        }
    }

    NavigableDialog {
        id: renamePcDialog
        property string label: qsTr("Enter the new name for this PC:")
        property string originalName
        property int pcIndex : -1;

        standardButtons: Dialog.Ok | Dialog.Cancel

        onOpened: {
            // Force keyboard focus on the textbox so keyboard navigation works
            editText.forceActiveFocus()
        }

        onClosed: {
            editText.clear()
        }

        onAccepted: {
            if (editText.text) {
                computerModel.renameComputer(pcIndex, editText.text)
            }
        }

        ColumnLayout {
            Label {
                text: renamePcDialog.label
                font.bold: true
            }

            TextField {
                id: editText
                placeholderText: renamePcDialog.originalName
                Layout.fillWidth: true
                focus: true

                Keys.onReturnPressed: {
                    renamePcDialog.accept()
                }

                Keys.onEnterPressed: {
                    renamePcDialog.accept()
                }
            }
        }
    }

    NavigableMessageDialog {
        id: showPcDetailsDialog
        property string pcDetails : "";
        text: showPcDetailsDialog.pcDetails
        imageSrc: "qrc:/res/baseline-help_outline-24px.svg"
        standardButtons: Dialog.Ok
    }

}
