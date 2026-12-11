import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Layouts 1.3
import "FogHubNote.js" as Note

FogHubPage {
    id: page
    objectName: qsTr("PC bookmark")
    property var account
    property int pcId
    property string pcName
    property bool syncing: false
    readonly property bool signedIn: !!account && account.state === "signedIn"
    readonly property var favorites: signedIn ? account.favorites : null
    readonly property bool ownsEditor: !!favorites && pcId > 0 && favorites.pcId === pcId
    readonly property string stateName: ownsEditor ? favorites.editorState : "idle"
    readonly property bool loaded: ownsEditor && favorites.editorLoaded
    readonly property bool editable: loaded && (stateName === "ready" || stateName === "conflict" || stateName === "error")
    readonly property string draft: loaded ? favorites.note : ""
    entryFocus: !signedIn ? signIn : editable ? field : retry.visible && retry.enabled ? retry : back

    function open() {
        if (StackView.status === StackView.Active && favorites && !ownsEditor && pcId > 0)
            favorites.openEditor(pcId)
    }
    StackView.onActivated: open()
    onFavoritesChanged: Qt.callLater(open)
    StackView.onDeactivating: if (ownsEditor) favorites.closeEditor()
    Connections {
        target: page.favorites
        function onSaved(id) {
            if (id === page.pcId && page.ownsEditor && page.StackView.status === StackView.Active)
                stackView.pop()
        }
    }
    function syncNote() {
        if (!field || field.text === draft) return
        syncing = true
        field.text = draft
        syncing = false
    }
    onDraftChanged: syncNote()
    function submit(removing) {
        if (!editable || StackView.status !== StackView.Active) return
        if (removing) favorites.remove()
        else favorites.save()
    }
    function bookmarkStatus() {
        if (!signedIn) return qsTr("Sign in to save this PC or edit its bookmark.")
        if (stateName === "conflict")
            return favorites.isFavorite ? qsTr("The saved note changed. Current note: %1").arg(favorites.savedNote || qsTr("No note")) :
                                          qsTr("This bookmark was removed on another device.")
        if (stateName === "uncertain") return qsTr("FogHub hasn’t confirmed the change. Check the bookmark again.")
        if (stateName === "checking" || stateName === "verifying") return qsTr("Checking bookmark…")
        if (stateName === "saving") return qsTr("Saving bookmark…")
        if (stateName === "loading") return qsTr("Loading bookmark…")
        switch (ownsEditor ? favorites.editorError : "") {
        case "session": return qsTr("Sign in again to view this bookmark.")
        case "missing": return qsTr("This PC is no longer available.")
        case "network": return qsTr("Couldn’t reach FogHub. Check your connection and try again.")
        case "length": case "validation": return qsTr("Check the note before saving.")
        case "unconfirmed": return qsTr("FogHub hasn’t confirmed the change. Check the bookmark again.")
        case "invalid": return qsTr("FogHub returned an unexpected response. Try again later.")
        case "service": return qsTr("FogHub is unavailable. Try again later.")
        default: return ""
        }
    }

    Flickable {
        id: scroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: form.height + 2 * page.gutter
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        ScrollBar.vertical: ScrollBar {}
        function reveal(item) {
            var top = item.mapToItem(contentItem, 0, 0).y
            if (top < contentY) contentY = Math.max(0, top - 4)
            else if (top + item.height > contentY + height)
                contentY = Math.min(contentHeight - height, top + item.height - height + 4)
        }
        ColumnLayout {
            id: form
            width: Math.min(page.bodyWidth, 580)
            anchors.horizontalCenter: parent.horizontalCenter
            y: page.gutter
            spacing: 12
            RowLayout {
                Layout.fillWidth: true
                Text {
                    Layout.fillWidth: true
                    text: (page.loaded && page.favorites.pcName) || page.pcName || qsTr("PC #%1").arg(page.pcId)
                    textFormat: Text.PlainText
                    color: "white"
                    font.pixelSize: page.width < 600 ? 26 : 32
                    font.weight: Font.Bold
                    wrapMode: Text.Wrap
                }
                FogHubRefreshButton {
                    id: refresh
                    visible: page.loaded && page.stateName !== "uncertain"
                    enabled: page.editable
                    onClicked: page.favorites.refreshEditor()
                    KeyNavigation.down: field
                    onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                }
            }
            Text {
                Layout.fillWidth: true
                visible: text.length > 0
                text: page.bookmarkStatus()
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                font.pixelSize: 15
                color: page.stateName === "conflict" || page.stateName === "uncertain" ? "#F8BF55" :
                       page.stateName === "error" ? "#FF958D" : "#BCBEC5"
            }
            Text {
                id: noteLabel
                Layout.fillWidth: true
                visible: page.loaded
                text: qsTr("Personal note")
                color: "#FFFFFF"
                font.pixelSize: 16
                font.weight: Font.DemiBold
            }
            ScrollView {
                Layout.fillWidth: true
                Layout.preferredHeight: 104
                visible: page.loaded
                clip: true
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                TextArea {
                    id: field
                    objectName: "bookmarkNote"
                    enabled: page.editable
                    activeFocusOnTab: true
                    selectByMouse: true
                    wrapMode: TextEdit.Wrap
                    textFormat: TextEdit.PlainText
                    color: "#FFFFFF"
                    selectedTextColor: "#142620"
                    selectionColor: "#83EACE"
                    font.pixelSize: 16
                    padding: 12
                    topInset: 0
                    bottomInset: 0
                    Accessible.name: noteLabel.text
                    background: Rectangle {
                        radius: 8
                        color: "#282B31"
                        border.color: field.activeFocus ? "#83EACE" : "#50545C"
                        border.width: field.activeFocus ? 2 : 1
                    }
                    onTextChanged: {
                        if (!page.editable || page.syncing) return
                        var next = Note.limit(text, page.draft, 200)
                        if (next !== text) {
                            var pos = Math.max(0, cursorPosition - (text.length - next.length))
                            page.syncing = true
                            text = next
                            cursorPosition = Math.min(pos, next.length)
                            page.syncing = false
                        }
                        page.favorites.setNote(next)
                    }
                    Keys.onDownPressed: function(event) {
                        if (cursorRectangle.y + cursorRectangle.height < positionToRectangle(length).y + 1)
                            event.accepted = false
                        else (save.enabled ? save : remove.visible ? remove : back).forceActiveFocus(Qt.TabFocusReason)
                    }
                    Keys.onUpPressed: function(event) {
                        if (cursorRectangle.y > positionToRectangle(0).y + 1) event.accepted = false
                        else refresh.forceActiveFocus(Qt.TabFocusReason)
                    }
                    onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                }
            }
            Text {
                objectName: "bookmarkCount"
                Layout.fillWidth: true
                visible: page.loaded
                text: qsTr("%1 / %2").arg(Note.characters(field.text).length).arg(200)
                horizontalAlignment: Text.AlignRight
                color: "#BCBEC5"
                font.pixelSize: 13
            }
            FogHubButton {
                id: signIn
                Layout.fillWidth: true
                visible: !page.signedIn
                accent: true
                text: qsTr("Sign in")
                onClicked: stackView.push("qrc:/gui/FogHubProfile.qml", {returnAfterSignIn:true})
                KeyNavigation.down: back
            }
            FogHubButton {
                id: retry
                Layout.fillWidth: true
                visible: page.signedIn && (page.stateName === "uncertain" || (page.stateName === "error" && !page.loaded))
                text: qsTr("Check bookmark")
                onClicked: page.favorites.refreshEditor()
                KeyNavigation.down: back
            }
            FogHubButton {
                id: useSaved
                Layout.fillWidth: true
                visible: page.stateName === "conflict"
                text: qsTr("Use saved version")
                onClicked: page.favorites.acceptServerNote()
                KeyNavigation.up: field
                KeyNavigation.down: save.enabled ? save : back
            }
            FogHubButton {
                id: save
                objectName: "bookmarkSave"
                Layout.fillWidth: true
                visible: page.loaded
                enabled: page.editable && (!page.favorites.isFavorite || page.favorites.dirty || page.favorites.conflict)
                opacity: enabled ? 1 : 0.6
                accent: true
                text: page.loaded && page.favorites.isFavorite ? qsTr("Save changes") : qsTr("Add to favorites")
                onClicked: page.submit(false)
                KeyNavigation.up: useSaved.visible ? useSaved : field
                KeyNavigation.down: remove.visible ? remove : back
                onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
            }
            FogHubButton {
                id: remove
                objectName: "bookmarkRemove"
                Layout.fillWidth: true
                visible: page.loaded && page.favorites.isFavorite
                enabled: page.editable
                text: qsTr("Remove from favorites")
                onClicked: page.submit(true)
                KeyNavigation.up: save.enabled ? save : field
                KeyNavigation.down: back
                onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
            }
            FogHubButton {
                id: back
                Layout.fillWidth: true
                text: qsTr("Back")
                onClicked: stackView.pop()
                KeyNavigation.up: remove.visible && remove.enabled ? remove : save.enabled ? save :
                                  retry.visible ? retry : signIn.visible ? signIn : null
                onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
            }
        }
    }
}
