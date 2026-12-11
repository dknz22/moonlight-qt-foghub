import QtQuick 2.9
import QtQuick.Controls 2.2

GridView {
    id: view
    property int columns: 1
    property Item upTarget
    property Item rightTarget
    property bool busy: false
    property bool failed: false
    property bool more: false
    property bool automaticPages: false
    property string emptyText
    property string emptyActionText
    // The footer is measured during GridView layout. Reading the model directly
    // avoids forcing GridView to lay itself out again while replacing rows.
    readonly property bool hasRows: !!model && (model.count !== undefined ? model.count > 0 : model.length > 0)
    signal chosen(int row)
    signal requested()
    signal emptyActionRequested()

    clip: true
    activeFocusOnTab: true
    keyNavigationEnabled: false
    highlightMoveDuration: 0
    boundsBehavior: Flickable.StopAtBounds
    cellWidth: Math.floor(width / columns)
    ScrollBar.vertical: ScrollBar {}

    function checkForMore() {
        if (!automaticPages || !visible || !count || busy || failed || !more || height <= 0 || cellHeight <= 0) return
        var lastVisible = Math.ceil((contentY - originY + height) / cellHeight) * columns
        if (lastVisible >= count - 3) requested()
    }
    onContentYChanged: if (automaticPages) Qt.callLater(checkForMore)
    onHeightChanged: if (automaticPages) Qt.callLater(checkForMore)
    onColumnsChanged: if (automaticPages) Qt.callLater(checkForMore)
    onVisibleChanged: if (automaticPages) Qt.callLater(checkForMore)
    onBusyChanged: if (automaticPages && !busy) Qt.callLater(checkForMore)
    onMoreChanged: if (automaticPages && more) Qt.callLater(checkForMore)

    function capturePosition(idAt) {
        if (!count || cellHeight <= 0) return null
        var top = Math.min(count - 1, Math.max(0, Math.floor((contentY - originY) / cellHeight)) * columns)
        return { top: top, topId: idAt(top), offset: contentY - originY - Math.floor(top / columns) * cellHeight,
                 selected: currentIndex, selectedId: currentIndex >= 0 ? idAt(currentIndex) : 0 }
    }

    function restorePosition(saved, idAt) {
        if (!saved || !count || cellHeight <= 0) return
        var top = Math.min(saved.top, count - 1)
        var selected = Math.min(saved.selected, count - 1)
        for (var i = 0; i < count; ++i) {
            var id = idAt(i)
            if (id === saved.topId) top = i
            if (id === saved.selectedId) selected = i
        }
        currentIndex = selected
        forceLayout()
        var offset = Math.floor(top / columns) * cellHeight + saved.offset
        contentY = originY + Math.max(0, Math.min(offset, contentHeight - height))
    }

    function choose(row) {
        if (row < 0 || row >= count) return
        // Selecting a partly visible tile normally scrolls its whole row into view.
        // Preserve the viewport the user will return to after reading the detail.
        var previousY = contentY
        currentIndex = row
        forceActiveFocus(Qt.TabFocusReason)
        contentY = previousY
        chosen(row)
    }

    function enter() {
        if (!count && footerItem && footerItem.action.visible) {
            footerItem.action.forceActiveFocus(Qt.TabFocusReason)
            return
        }
        forceActiveFocus(Qt.TabFocusReason)
        if (currentIndex < 0 && count) currentIndex = 0
    }

    Keys.onLeftPressed: currentIndex = Math.max(0, currentIndex - 1)
    Keys.onRightPressed: {
        if (rightTarget && rightTarget.visible && rightTarget.enabled) rightTarget.forceActiveFocus(Qt.TabFocusReason)
        else currentIndex = Math.min(count - 1, currentIndex + 1)
    }
    Keys.onUpPressed: {
        if (currentIndex >= columns)
            currentIndex -= columns
        else if (upTarget)
            upTarget.forceActiveFocus(Qt.TabFocusReason)
    }
    Keys.onDownPressed: {
        if (currentIndex + columns < count) {
            currentIndex += columns
        } else if (Math.floor(currentIndex / columns) < Math.floor((count - 1) / columns)) {
            currentIndex = count - 1
        } else if (footerItem && footerItem.action.visible) {
            positionViewAtEnd()
            footerItem.action.forceActiveFocus(Qt.TabFocusReason)
        }
    }
    Keys.onReturnPressed: choose(currentIndex)
    Keys.onEnterPressed: choose(currentIndex)
    Keys.onSpacePressed: choose(currentIndex)
    Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Home || event.key === Qt.Key_End) {
            currentIndex = event.key === Qt.Key_Home ? 0 : count - 1
            event.accepted = true
        }
    }

    footer: Item {
        width: view.width
        readonly property bool canReset: !view.hasRows && !view.busy && !view.failed && view.emptyActionText.length > 0
        height: footerState.implicitHeight + (canReset ? emptyAction.height + 10 : 0) + (view.hasRows ? 20 : 54)
        readonly property Item action: canReset ? emptyAction : footerState.action
        FogHubState {
            id: footerState
            width: parent.width
            y: view.hasRows ? 4 : 32
            busy: view.busy
            failed: view.failed
            more: view.more && !view.automaticPages
            message: view.hasRows ? "" : view.emptyText
            onRequested: {
                view.forceActiveFocus(Qt.TabFocusReason)
                view.requested()
            }
            Keys.onUpPressed: if (!view.count && view.upTarget) view.upTarget.forceActiveFocus(Qt.TabFocusReason)
                              else view.forceActiveFocus(Qt.TabFocusReason)
        }
        FogHubButton {
            id: emptyAction
            objectName: "emptyCatalogAction"
            anchors.horizontalCenter: parent.horizontalCenter
            y: footerState.y + footerState.implicitHeight + 10
            visible: parent.canReset
            text: view.emptyActionText
            onClicked: view.emptyActionRequested()
            Keys.onUpPressed: if (view.upTarget) view.upTarget.forceActiveFocus(Qt.TabFocusReason)
        }
    }
}
