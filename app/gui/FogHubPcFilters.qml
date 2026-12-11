import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Controls.Material 2.2
import QtQuick.Layouts 1.3
import QtQuick.Window 2.2

Item {
    id: chooser
    property var regions: []
    property var filters: ({ regionId: 0, maxPing: null, maxPrice: null, minRating: null, order: "foghub" })
    property bool regionsBusy: false
    property bool regionsFailed: false
    signal regionsRequested()
    signal applied(var value)

    property int draftRegion: 0
    property bool editingRegion: false
    property Item filtersOpener
    property Item regionOpener
    readonly property var orders: ["foghub", "ping", "price", "rating"]
    readonly property var choices: {
        var all = [{ id: 0, name: qsTr("All regions") }].concat(regions)
        if (draftRegion > 0 && regionIndex(all, draftRegion) < 0)
            all.push({ id: draftRegion, name: qsTr("Region %1").arg(draftRegion) })
        return all
    }

    function regionIndex(items, id) {
        for (var i = 0; i < items.length; ++i)
            if (items[i].id === id) return i
        return -1
    }

    function localized(value) {
        if (value === null || value === undefined) return ""
        var str = String(value)
        // Very small ratings can be stored in scientific notation by JavaScript.
        if (str.indexOf("e-") >= 0)
            str = Number(value).toFixed(23).replace(/0+$/, "")
        return str.replace(".", Qt.locale().decimalPoint)
    }

    function setDraft(source) {
        draftRegion = source.regionId || 0
        ping.text = localized(source.maxPing)
        price.text = localized(source.maxPrice)
        rating.text = localized(source.minRating)
        order.currentIndex = Math.max(0, orders.indexOf(source.order))
        ping.errorText = price.errorText = rating.errorText = ""
    }

    function openFilters() {
        filtersOpener = Window.window ? Window.window.activeFocusItem : null
        setDraft(filters)
        fields.contentY = 0
        advanced.open()
    }

    function openRegions() {
        pickRegion(false)
    }
    function dismiss() {
        if (regionDialog.visible) regionDialog.close()
        if (advanced.visible) advanced.close()
    }

    function pickRegion(fromFilters) {
        regionOpener = Window.window ? Window.window.activeFocusItem : null
        editingRegion = fromFilters
        if (!editingRegion) draftRegion = filters.regionId || 0
        regionsRequested()
        regionDialog.open()
    }

    function chooseRegion(region) {
        draftRegion = region.id
        regionDialog.close()
        if (!editingRegion) {
            applied({ regionId: draftRegion, maxPing: filters.maxPing, maxPrice: filters.maxPrice,
                      minRating: filters.minRating, order: filters.order })
        }
    }

    // Validate kopecks as digits to avoid rounding an invalid third decimal or a 64-bit overflow.
    function parseLimit(field, kind) {
        var str = field.text.trim().replace(",", ".")
        if (!str) return null
        var value = Number(str)
        var parts = str.split(".")
        var whole = parts[0].replace(/^0+/, "") || "0"
        var fraction = parts[1] || ""
        var decimal = /^(?:\d+(?:\.\d*)?|\.\d+)$/.test(str)
        if (kind === "ping") {
            if (!/^\d+$/.test(str) || value > 2147483647)
                field.errorText = qsTr("Enter a whole number from 0 to 2147483647.")
        } else if (kind === "price") {
            var cents = (whole + (fraction + "00").slice(0, 2)).replace(/^0+/, "")
            if (!decimal || /[1-9]/.test(fraction.slice(2)) || cents.length > 19 ||
                    (cents.length === 19 && cents > "9223372036854775807"))
                field.errorText = qsTr("Enter a valid nonnegative price in rubles and kopeks.")
        } else if (!decimal || value > 5 || (whole === "5" && /[1-9]/.test(fraction))) {
            field.errorText = qsTr("Enter a rating from 0 to 5.")
        }
        return value
    }

    function submit() {
        var maxPing = parseLimit(ping, "ping")
        var maxPrice = parseLimit(price, "price")
        var minRating = parseLimit(rating, "rating")
        var invalid = [ping, price, rating].filter(function(field) { return !!field.errorText })
        if (invalid.length) {
            invalid[0].input.forceActiveFocus(Qt.TabFocusReason)
            fields.reveal(invalid[0])
            return
        }
        advanced.close()
        applied({ regionId: draftRegion, maxPing: maxPing, maxPrice: maxPrice,
                  minRating: minRating, order: orders[order.currentIndex] })
    }

    Popup {
        id: advanced
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(510, parent ? Math.max(1, parent.width - 24) : 510)
        height: Math.min(parent ? Math.max(1, parent.height - 24) : 570,
                         form.implicitHeight + 2 * padding)
        modal: true
        Overlay.modal: Rectangle { color: "#99000000" }
        focus: true
        padding: width < 400 ? 14 : 22
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        Material.theme: Material.Dark
        Material.accent: "#83EACE"
        onOpened: regionButton.forceActiveFocus(Qt.TabFocusReason)
        onClosed: if (chooser.filtersOpener) chooser.filtersOpener.forceActiveFocus(Qt.TabFocusReason)
        background: Rectangle {
            radius: 12
            color: "#1B1D22"
            border.color: "#50545C"
        }
        contentItem: ColumnLayout {
            id: form
            spacing: 14
            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Computer filters")
                    font.pixelSize: 23
                    font.weight: Font.Bold
                    color: "#FFFFFF"
                    wrapMode: Text.Wrap
                }
                FogHubButton {
                    id: cancel
                    implicitWidth: 38
                    text: "×"
                    Accessible.name: qsTr("Cancel")
                    onClicked: advanced.close()
                    KeyNavigation.down: regionButton
                }
            }
            Flickable {
                id: fields
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredHeight: body.implicitHeight
                implicitHeight: body.implicitHeight
                contentWidth: width
                contentHeight: body.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                ScrollBar.vertical: ScrollBar {}
                function reveal(item) {
                    var y = item.mapToItem(body, 0, 0).y
                    if (y < contentY) contentY = y
                    else if (y + item.height > contentY + height)
                        contentY = Math.max(0, y + item.height - height)
                }
                ColumnLayout {
                    id: body
                    width: fields.width - (fields.contentHeight > fields.height ? 10 : 0)
                    spacing: 13
                    FogHubButton {
                        id: regionButton
                        Layout.fillWidth: true
                        text: qsTr("Region · %1").arg(chooser.choices[Math.max(0, chooser.regionIndex(chooser.choices, chooser.draftRegion))].name)
                        onActiveFocusChanged: if (activeFocus) fields.reveal(this)
                        onClicked: chooser.pickRegion(true)
                        KeyNavigation.up: cancel
                        KeyNavigation.down: ping.input
                    }
                    FogHubFilterNumber {
                        id: ping
                        Layout.fillWidth: true
                        label: qsTr("Maximum FogHub ping, ms")
                        suggestions: [10, 20, 30, 50, 100]
                        previousField: regionButton
                        nextField: price.input
                        onFocused: fields.reveal(this)
                    }
                    FogHubFilterNumber {
                        id: price
                        Layout.fillWidth: true
                        fractional: true
                        label: qsTr("Maximum hourly price, ₽")
                        suggestions: [30, 50, 80, 100, 150]
                        previousField: ping.input
                        nextField: rating.input
                        onFocused: fields.reveal(this)
                    }
                    FogHubFilterNumber {
                        id: rating
                        Layout.fillWidth: true
                        fractional: true
                        label: qsTr("Minimum PC rating")
                        suggestions: [3, 4, 4.5, 4.8, 5]
                        previousField: price.input
                        nextField: order
                        onFocused: fields.reveal(this)
                    }
                    ColumnLayout {
                        id: sortField
                        Layout.fillWidth: true
                        spacing: 5
                        Text {
                            text: qsTr("Sort by")
                            color: "#BCBEC5"
                            font.pixelSize: 14
                        }
                        FogHubButton {
                            id: order
                            property int currentIndex: 0
                            readonly property var labels: [qsTr("FogHub order"), qsTr("Lowest ping first"),
                                                           qsTr("Lowest price first"), qsTr("Highest rating first")]
                            Layout.fillWidth: true
                            Layout.preferredHeight: 44
                            text: labels[currentIndex]
                            Accessible.name: qsTr("Sort by") + " · " + text
                            onActiveFocusChanged: if (activeFocus) fields.reveal(sortField)
                            onClicked: orderMenu.open()
                            KeyNavigation.up: rating.input
                            KeyNavigation.down: apply
                            contentItem: RowLayout {
                                Text {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 13
                                    text: order.text
                                    font.pixelSize: 16
                                    color: "#FFFFFF"
                                    elide: Text.ElideRight
                                }
                                Text {
                                    Layout.rightMargin: 14
                                    text: "▾"
                                    font.pixelSize: 18
                                    color: "#BCBEC5"
                                }
                            }
                            background: Rectangle {
                                radius: 8
                                color: "#282B31"
                                border.color: order.activeFocus ? "#83EACE" : "#50545C"
                                border.width: order.activeFocus ? 2 : 1
                            }
                            Menu {
                                id: orderMenu
                                y: order.height
                                width: order.width
                                margins: 8
                                onOpened: itemAt(order.currentIndex).forceActiveFocus(Qt.TabFocusReason)
                                onClosed: order.forceActiveFocus(Qt.TabFocusReason)
                                Instantiator {
                                    model: order.labels
                                    delegate: MenuItem {
                                        text: modelData
                                        checkable: true
                                        checked: index === order.currentIndex
                                        onTriggered: order.currentIndex = index
                                    }
                                    onObjectAdded: function(index, object) { orderMenu.insertItem(index, object) }
                                    onObjectRemoved: function(index, object) { orderMenu.removeItem(object) }
                                }
                            }
                        }
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                FogHubButton {
                    id: reset
                    Layout.fillWidth: true
                    text: qsTr("Reset")
                    onClicked: chooser.setDraft({})
                    KeyNavigation.up: order
                    KeyNavigation.right: apply
                }
                FogHubButton {
                    id: apply
                    Layout.fillWidth: true
                    text: qsTr("Apply")
                    accent: true
                    onClicked: chooser.submit()
                    KeyNavigation.up: order
                    KeyNavigation.left: reset
                }
            }
        }
    }

    Popup {
        id: regionDialog
        parent: Overlay.overlay
        anchors.centerIn: parent
        width: Math.min(400, parent ? Math.max(1, parent.width - 24) : 400)
        height: Math.min(parent ? Math.max(1, parent.height - 24) : 520, 520,
                         rowLayout.implicitHeight + 2 * padding)
        modal: true
        Overlay.modal: Rectangle { color: "#99000000" }
        focus: true
        padding: 16
        closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
        Material.theme: Material.Dark
        Material.accent: "#83EACE"
        onOpened: {
            if (regionList.visible) {
                regionList.focusSelection()
            } else {
                closeRegion.forceActiveFocus(Qt.TabFocusReason)
            }
        }
        onClosed: if (chooser.regionOpener) chooser.regionOpener.forceActiveFocus(Qt.TabFocusReason)
        background: Rectangle {
            radius: 12
            color: "#1B1D22"
            border.color: "#50545C"
        }
        contentItem: ColumnLayout {
            id: rowLayout
            spacing: 12
            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    text: qsTr("Region")
                    color: "#FFFFFF"
                    font.pixelSize: 22
                    font.weight: Font.Bold
                }
                FogHubButton {
                    id: closeRegion
                    implicitWidth: 38
                    text: "×"
                    Accessible.name: qsTr("Cancel")
                    onClicked: regionDialog.close()
                    KeyNavigation.down: regionList.visible ? regionList : regionState.action
                }
            }
            FogHubState {
                id: regionState
                Layout.fillWidth: true
                visible: chooser.regionsBusy || chooser.regionsFailed
                busy: chooser.regionsBusy
                failed: chooser.regionsFailed
                onRequested: chooser.regionsRequested()
            }
            ListView {
                id: regionList
                visible: !chooser.regionsBusy && !chooser.regionsFailed
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredHeight: count * 44
                implicitHeight: count * 44
                model: chooser.choices
                function focusSelection() {
                    if (!regionDialog.opened || !visible) return
                    currentIndex = Math.max(0, chooser.regionIndex(chooser.choices, chooser.draftRegion))
                    positionViewAtIndex(currentIndex, ListView.Contain)
                    forceActiveFocus(Qt.TabFocusReason)
                }
                onModelChanged: if (regionDialog.opened) Qt.callLater(focusSelection)
                onVisibleChanged: if (regionDialog.opened && visible) Qt.callLater(focusSelection)
                activeFocusOnTab: true
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                highlightMoveDuration: 0
                ScrollBar.vertical: ScrollBar {}
                Keys.onReturnPressed: if (currentIndex >= 0) chooser.chooseRegion(model[currentIndex])
                Keys.onEnterPressed: if (currentIndex >= 0) chooser.chooseRegion(model[currentIndex])
                Keys.onUpPressed: function(event) {
                    if (currentIndex === 0) closeRegion.forceActiveFocus(Qt.TabFocusReason)
                    else event.accepted = false
                }
                delegate: AbstractButton {
                    id: option
                    width: regionList.width - (regionList.contentHeight > regionList.height ? 8 : 0)
                    height: 44
                    text: modelData.name
                    focusPolicy: Qt.NoFocus
                    hoverEnabled: true
                    Accessible.role: Accessible.RadioButton
                    Accessible.checked: modelData.id === chooser.draftRegion
                    Accessible.name: text
                    onClicked: chooser.chooseRegion(modelData)
                    background: Rectangle {
                        radius: 7
                        color: option.hovered || index === regionList.currentIndex ? "#282B31" : "transparent"
                        border.width: regionList.activeFocus && index === regionList.currentIndex ? 2 : 0
                        border.color: "#83EACE"
                    }
                    contentItem: RowLayout {
                        spacing: 10
                        Rectangle {
                            Layout.leftMargin: 12
                            width: 16; height: 16; radius: 8
                            color: "transparent"
                            border.color: modelData.id === chooser.draftRegion ? "#83EACE" : "#BCBEC5"
                            Rectangle {
                                anchors.centerIn: parent
                                width: 8; height: 8; radius: 4
                                color: "#83EACE"
                                visible: modelData.id === chooser.draftRegion
                            }
                        }
                        Text {
                            Layout.fillWidth: true
                            Layout.rightMargin: 12
                            text: option.text
                            textFormat: Text.PlainText
                            font.pixelSize: 15
                            color: "#FFFFFF"
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }
}
