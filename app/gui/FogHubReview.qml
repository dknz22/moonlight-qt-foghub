import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Layouts 1.3
import FogHubReview 1.0 as Backend
import "FogHubNote.js" as Note

FogHubPage {
    id: page
    objectName: qsTr("Session review")
    property var account
    property var sessionId
    property int pcId
    property string pcName
    property string gameName

    readonly property bool signedIn: !!account && account.state === "signedIn"
    readonly property bool hasForm: signedIn && review.loaded
    readonly property bool editable: hasForm && review.state === "ready"
    readonly property bool conflict: review.ratingConflict || review.commentConflict
    readonly property int selectedRating: review.rating
    readonly property string draftComment: hasForm ? review.comment : ""
    property bool syncingComment: false
    property bool ratingMissing: false
    property bool awaitingSave: false
    property Item selectedStar: null
    onSelectedRatingChanged: if (stars.count) selectedStar = stars.itemAt(Math.max(0, Math.min(4, selectedRating - 1)))
    entryFocus: useSaved.visible && useSaved.enabled ? useSaved :
                (editable ? selectedStar : retry.visible && retry.enabled ? retry : cancel)

    Backend.FogHubReview {
        id: review
        account: page.account
        onSaved: {
            if (page.awaitingSave && page.signedIn && page.StackView.status === StackView.Active &&
                    sessionId === page.sessionId && pcId === page.pcId) {
                page.awaitingSave = false
                stackView.pop()
            }
        }
    }

    function syncComment() {
        if (!comment || comment.text === draftComment) return
        syncingComment = true
        comment.text = draftComment
        syncingComment = false
    }

    function saveReview() {
        if (!editable) return
        if (review.rating < 1 || review.rating > 5) {
            ratingMissing = true
            stars.itemAt(0).forceActiveFocus(Qt.TabFocusReason)
            return
        }
        awaitingSave = true
        review.save()
    }

    function feedbackText() {
        if (!signedIn || review.error === "session") return qsTr("Sign in again to review this PC.")
        switch (review.state) {
        case "loading": return qsTr("Loading review…")
        case "checking": return qsTr("Checking for changes…")
        case "saving": return qsTr("Saving review…")
        case "verifying": return qsTr("Checking whether your review was saved…")
        case "uncertain": return qsTr("FogHub hasn’t confirmed the save. Check the review before trying again.")
        }
        switch (review.error) {
        case "network": return qsTr("Couldn’t reach FogHub. Check your connection and try again.")
        case "forbidden": return qsTr("This account cannot review this PC.")
        case "active": return qsTr("You can rate the PC after the session ends.")
        case "changed":
        case "missing": return qsTr("This session is no longer available for review.")
        case "limited": return qsTr("Too many requests. Try again later.")
        case "invalid": return qsTr("FogHub returned an unexpected response. Try again later.")
        case "service": return qsTr("FogHub is unavailable. Try again later.")
        case "unconfirmed": return qsTr("Your edits have not been confirmed. Check the saved review.")
        case "validation": return qsTr("Check your rating and comment before saving.")
        default: return ""
        }
    }

    onDraftCommentChanged: syncComment()
    function loadIfNeeded() {
        if (signedIn && (review.sessionId !== sessionId || review.pcId !== pcId))
            review.load(sessionId, pcId)
    }

    Component.onCompleted: loadIfNeeded()
    StackView.onActivating: loadIfNeeded()
    StackView.onDeactivating: {
        awaitingSave = false
        review.cancel()
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: page.gutter
        anchors.rightMargin: page.gutter
        anchors.bottomMargin: Math.min(20, page.gutter)
        spacing: 12

        Flickable {
            id: scroll
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: form.height + page.gutter + 8
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}
            function reveal(item) {
                if (!item || !item.visible) return
                var y = item.mapToItem(contentItem, 0, 0).y
                if (y < contentY) contentY = Math.max(0, y - 6)
                else if (y + item.height > contentY + height)
                    contentY = Math.max(0, Math.min(contentHeight - height, y + item.height + 6 - height))
            }
            ColumnLayout {
                id: form
                width: Math.min(scroll.width, 680)
                anchors.horizontalCenter: parent.horizontalCenter
                y: page.gutter
                spacing: 10
                Text {
                    Layout.fillWidth: true
                    text: page.pcName
                    textFormat: Text.PlainText
                    color: "#FFFFFF"
                    font.pixelSize: page.width < 600 ? 26 : 32
                    font.weight: Font.Bold
                    wrapMode: Text.Wrap
                }
                Text {
                    Layout.fillWidth: true
                    visible: !!text && text !== page.pcName
                    text: page.gameName
                    textFormat: Text.PlainText
                    color: "#BEC4CB"
                    font.pixelSize: 16
                    wrapMode: Text.Wrap
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 8
                    spacing: 6
                    visible: page.hasForm
                    Text {
                        text: qsTr("Your rating")
                        color: "#FFFFFF"
                        font.pixelSize: 16
                        font.weight: Font.DemiBold
                    }
                    Row {
                        spacing: 2
                        Repeater {
                            id: stars
                            model: 5
                            onItemAdded: function(index, item) {
                                if (index === Math.max(0, page.selectedRating - 1)) page.selectedStar = item
                            }
                            delegate: AbstractButton {
                                id: star
                                readonly property int value: index + 1
                                objectName: "reviewStar" + value
                                width: Math.min(48, (form.width - 8) / 5)
                                height: 46
                                enabled: page.editable
                                activeFocusOnTab: true
                                hoverEnabled: true
                                Accessible.role: Accessible.RadioButton
                                Accessible.name: qsTr("%1 of 5 stars").arg(value)
                                Accessible.checked: page.selectedRating === value
                                contentItem: Text {
                                    text: star.value <= page.selectedRating ? "★" : "☆"
                                    color: star.value <= page.selectedRating || star.hovered ? "#83EACE" : "#B9BFC6"
                                    font.family: "Segoe UI Symbol"
                                    font.pixelSize: 34
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                                background: Rectangle {
                                    color: star.hovered || star.activeFocus ? "#293633" : "transparent"
                                    radius: 8
                                    border.width: star.activeFocus ? 2 : 0
                                    border.color: "#83EACE"
                                }
                                function choose(value) {
                                    if (!page.editable || value < 1 || value > 5) return
                                    page.ratingMissing = false
                                    review.rating = value
                                    stars.itemAt(value - 1).forceActiveFocus(Qt.TabFocusReason)
                                }
                                onClicked: choose(value)
                                onActiveFocusChanged: if (activeFocus) scroll.reveal(star)
                                Keys.onLeftPressed: choose(value - 1)
                                Keys.onRightPressed: choose(value + 1)
                                Keys.onReturnPressed: choose(value)
                                Keys.onEnterPressed: choose(value)
                                KeyNavigation.down: comment
                            }
                        }
                    }
                    Text {
                        objectName: "reviewRatingError"
                        Layout.fillWidth: true
                        visible: page.ratingMissing || review.ratingError
                        text: qsTr("Choose a rating from 1 to 5.")
                        color: "#FF958D"
                        wrapMode: Text.Wrap
                    }
                    Text {
                        Layout.topMargin: 9
                        text: qsTr("Comment")
                        color: "#FFFFFF"
                        font.pixelSize: 16
                        font.weight: Font.DemiBold
                    }
                    ScrollView {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 116
                        clip: true
                        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                        TextArea {
                            id: comment
                            objectName: "reviewComment"
                            enabled: page.editable
                            activeFocusOnTab: true
                            selectByMouse: true
                            wrapMode: TextEdit.Wrap
                            textFormat: TextEdit.PlainText
                            color: "#FFFFFF"
                            selectedTextColor: "#142620"
                            selectionColor: "#83EACE"
                            font.pixelSize: 16
                            leftPadding: 12
                            rightPadding: 12
                            topPadding: 12
                            bottomPadding: 12
                            topInset: 0
                            bottomInset: 0
                            Accessible.name: qsTr("Comment")
                            background: Rectangle {
                                radius: 8
                                color: "#24272D"
                                border.width: comment.activeFocus ? 2 : 1
                                border.color: review.commentError ? "#FF958D" : comment.activeFocus ? "#83EACE" : "#545963"
                            }
                            onTextChanged: {
                                if (!page.editable || page.syncingComment) return
                                var next = Note.limit(text, review.comment, 2000)
                                if (next !== text) {
                                    var pos = Math.max(0, cursorPosition - (text.length - next.length))
                                    page.syncingComment = true
                                    text = next
                                    cursorPosition = Math.min(pos, next.length)
                                    page.syncingComment = false
                                }
                                review.comment = next
                            }
                            onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                            Keys.onDownPressed: function(event) {
                                if (cursorRectangle.y + cursorRectangle.height < positionToRectangle(length).y + 1)
                                    event.accepted = false
                                else (useSaved.visible ? useSaved : save).forceActiveFocus(Qt.TabFocusReason)
                            }
                            Keys.onUpPressed: function(event) {
                                if (cursorRectangle.y > positionToRectangle(0).y + 1) event.accepted = false
                                else page.selectedStar.forceActiveFocus(Qt.TabFocusReason)
                            }
                            KeyNavigation.tab: useSaved.visible ? useSaved : save
                            KeyNavigation.backtab: page.selectedStar
                        }
                    }
                    Text {
                        objectName: "reviewCounter"
                        Layout.fillWidth: true
                        text: qsTr("%1 / %2").arg(review.commentLength).arg(2000)
                        horizontalAlignment: Text.AlignRight
                        color: "#BEC4CB"
                        font.pixelSize: 13
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: review.commentError
                        text: qsTr("Check your comment. The limit is 2000 characters.")
                        color: "#FF958D"
                        wrapMode: Text.Wrap
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: !!review.answer
                        text: qsTr("Reply")
                        color: "#83EACE"
                        font.weight: Font.DemiBold
                        font.pixelSize: 16
                    }
                    Text {
                        objectName: "reviewAnswer"
                        Layout.fillWidth: true
                        visible: !!text
                        text: review.answer
                        textFormat: Text.PlainText
                        color: "#DFE4E8"
                        wrapMode: Text.Wrap
                        font.pixelSize: 15
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    visible: page.hasForm && page.conflict
                    spacing: 6
                    Text {
                        Layout.fillWidth: true
                        text: qsTr("The review changed on FogHub. Save again to keep your edits.")
                        color: "#F1C887"
                        font.pixelSize: 15
                        wrapMode: Text.Wrap
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: review.ratingConflict
                        text: qsTr("Saved rating: %1 / 5").arg(review.savedRating)
                        color: "#DFE4E8"
                        wrapMode: Text.Wrap
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: review.commentConflict
                        text: qsTr("Saved comment: %1").arg(review.savedComment)
                        textFormat: Text.PlainText
                        color: "#DFE4E8"
                        wrapMode: Text.Wrap
                    }
                    FogHubButton {
                        id: useSaved
                        objectName: "reviewUseSaved"
                        Layout.maximumWidth: form.width
                        text: qsTr("Use FogHub’s edits")
                        enabled: page.editable
                        onClicked: review.useSaved()
                        onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                        KeyNavigation.up: comment
                        KeyNavigation.down: save
                    }
                }
            }
        }
        Text {
            id: feedback
            objectName: "reviewFeedback"
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: form.width
            Layout.maximumWidth: form.width
            text: page.feedbackText()
            visible: !!text
            color: review.error || !page.signedIn || review.state === "uncertain" ? "#FFB3A9" : "#BEC4CB"
            font.pixelSize: 15
            wrapMode: Text.Wrap
        }
        GridLayout {
            Layout.alignment: Qt.AlignHCenter
            Layout.preferredWidth: form.width
            Layout.maximumWidth: form.width
            columns: form.width < 475 ? 2 : 3
            rowSpacing: 8
            columnSpacing: 8
            FogHubButton {
                id: save
                objectName: "reviewSave"
                Layout.fillWidth: true
                Layout.columnSpan: parent.columns === 2 ? 2 : 1
                visible: page.hasForm
                enabled: page.editable
                opacity: enabled ? 1 : 0.55
                accent: true
                text: qsTr("Save review")
                onClicked: page.saveReview()
                KeyNavigation.up: useSaved.visible && useSaved.enabled ? useSaved : comment
                KeyNavigation.right: cancel
                KeyNavigation.down: cancel
            }
            FogHubButton {
                id: cancel
                objectName: "reviewCancel"
                Layout.fillWidth: true
                text: qsTr("Cancel")
                onClicked: stackView.pop()
                KeyNavigation.up: save.enabled ? save : null
                KeyNavigation.left: save.enabled ? save : null
                KeyNavigation.right: retry.enabled && retry.visible ? retry : null
            }
            FogHubButton {
                id: retry
                objectName: "reviewRetry"
                Layout.fillWidth: true
                visible: page.signedIn && review.error !== "session"
                enabled: review.state === "error" || review.state === "ready" || review.state === "uncertain"
                opacity: enabled ? 1 : 0.55
                text: review.state === "uncertain" ? qsTr("Check review") : review.error ? qsTr("Retry") : qsTr("Refresh")
                onClicked: if (enabled) review.refresh()
                KeyNavigation.left: cancel
                KeyNavigation.up: save.enabled ? save : cancel
            }
        }
    }
}
