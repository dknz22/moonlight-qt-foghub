import QtQuick 2.9
import QtQuick.Controls 2.2
import QtQuick.Layouts 1.3
import FogHubAccount 1.0 as Backend

FogHubHistoryPage {
    id: page
    objectName: qsTr("Profile")
    readonly property var account: Backend.FogHubAccount
    property bool returnAfterSignIn: false
    readonly property string accountState: account.state
    readonly property bool signingIn: accountState === "signedOut"
    readonly property bool verifying: accountState === "codeRequired"
    readonly property bool signedIn: accountState === "signedIn"
    readonly property bool restoring: accountState === "restoring"
    readonly property string serverError: !account.busy && !editing ? account.error : ""
    property bool attempted: false
    property bool editing: false
    property Item profileEntry: balance
    readonly property bool sideBySide: signedIn && desktopBodyWidth >= 820
    readonly property Item historyEntry: recent.item ? recent.item.historyButton : null
    property Item loginEntry: username.field
    entryFocus: signingIn ? loginEntry : verifying ? code.field : signedIn ? profileEntry : restoring && account.busy ? scroll :
                (actions.itemAt(0) || scroll)

    function returnToTerms() {
        var view = page.StackView.view
        if (returnAfterSignIn && signedIn && view && view.currentItem === page && page.StackView.status === StackView.Active)
            view.pop()
    }

    StackView.onActivated: if (returnAfterSignIn && signedIn) Qt.callLater(returnToTerms)
    Component.onCompleted: if (signedIn && !returnAfterSignIn) account.refresh()

    function clearSecrets() {
        if (password) password.field.clear()
        if (code) code.field.clear()
    }

    onAccountStateChanged: {
        var moveFocus = activeFocus && visible
        clearSecrets()
        loginEntry = username.field
        profileEntry = balance
        attempted = false
        editing = false
        if (accountState === "signedIn" && username) username.field.clear()
        if (scroll) scroll.contentY = 0
        if (moveFocus) Qt.callLater(focusEntry)
        if (returnAfterSignIn && accountState === "signedIn") Qt.callLater(returnToTerms)
    }
    function focusEntry() {
        if (visible && activeFocus && entryFocus) entryFocus.forceActiveFocus(Qt.TabFocusReason)
    }

    function openForm(button, mode) {
        if (signingIn && !account.busy) {
            loginEntry = button
            clearSecrets()
            stackView.push("qrc:/gui/FogHubAccess.qml", {account: account, mode: mode})
        } else if (signedIn) {
            profileEntry = button
            stackView.push("qrc:/gui/FogHubSettings.qml", {account: account, mode: mode})
        }
    }

    function handleBack(event) {
        if (verifying) account.cancelCode()
        else event.accepted = false
    }
    Keys.onEscapePressed: function(event) { handleBack(event) }
    Keys.onBackPressed: function(event) { handleBack(event) }
    onVisibleChanged: {
        if (!visible) {
            clearSecrets()
            attempted = false
        } else if (signedIn && !returnAfterSignIn) account.refresh()
    }

    function submit() {
        if (account.busy) return
        attempted = true
        if (signingIn) {
            if (!username.text.trim() || !password.text.length) {
                var invalid = username.text.trim() ? password : username
                invalid.field.forceActiveFocus(Qt.TabFocusReason)
                scroll.reveal(invalid)
                return
            }
            attempted = false
            editing = false
            account.login(username.text.trim(), password.text)
            password.field.clear()
        } else if (verifying) {
            if (!code.text.trim()) {
                code.field.forceActiveFocus(Qt.TabFocusReason)
                return
            }
            attempted = false
            editing = false
            account.confirmCode(code.text.trim())
            code.field.clear()
        }
    }

    function errorMessage(reason) {
        switch (reason) {
        case "forbidden": return accessDeniedMessage
        case "expired": return qsTr("The code has expired. Sign in again to get a new one.")
        case "limited": return qsTr("Too many attempts. Try again later.")
        case "network": return qsTr("Couldn’t reach FogHub. Check your connection and try again.")
        case "invalid": return qsTr("FogHub returned an unexpected response. Try again later.")
        case "session": return qsTr("Your saved sign-in is unavailable. Sign in again.")
        case "service": return qsTr("FogHub is unavailable. Try again later.")
        default: return ""
        }
    }

    Flickable {
        id: scroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: form.height + page.gutter * 2
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        ScrollBar.vertical: ScrollBar {}
        function reveal(item) {
            if (!item || !item.visible || !page.visible) return
            var y = item.mapToItem(contentItem, 0, 0).y
            if (y < contentY) contentY = Math.max(0, y - 6)
            else if (y + item.height > contentY + height)
                contentY = Math.max(0, Math.min(contentHeight - height, y + item.height + 6 - height))
        }

        ColumnLayout {
            id: form
            y: page.gutter
            anchors.horizontalCenter: parent.horizontalCenter
            width: page.signedIn ? page.desktopBodyWidth : Math.min(460, page.bodyWidth)
            spacing: 16
            Text {
                Layout.fillWidth: true
                Layout.bottomMargin: page.sideBySide ? 8 : 0
                visible: page.signedIn
                text: qsTr("Profile")
                color: "#FFFFFF"
                font.pixelSize: page.width < 600 ? 26 : 31
                font.weight: Font.Bold
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                Image {
                    width: 32; height: 32
                    source: "../res/foghub_profile_user.svg"
                }
                Text {
                    Layout.fillWidth: true
                    text: page.signingIn ? qsTr("Sign in to FogHub") :
                          page.verifying ? qsTr("Confirm sign-in") :
                          page.signedIn ? account.userName : qsTr("FogHub account")
                    textFormat: Text.PlainText
                    Accessible.role: Accessible.StaticText
                    Accessible.name: text
                    font.pixelSize: page.width < 600 ? 26 : 31
                    font.weight: Font.Bold
                    color: "#FFFFFF"
                    wrapMode: Text.Wrap
                }
            }

            FogHubAuthField {
                id: username
                Layout.fillWidth: true
                visible: page.signingIn
                label: qsTr("Username")
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                readOnly: account.busy
                errorText: page.attempted && !text.trim() ? qsTr("Enter your username.") : ""
                onEdited: page.editing = true
                onFocused: scroll.reveal(this)
                onAccepted: password.field.forceActiveFocus(Qt.TabFocusReason)
                nextField: password.field
            }
            FogHubAuthField {
                id: password
                Layout.fillWidth: true
                visible: page.signingIn
                label: qsTr("Password")
                echoMode: TextInput.Password
                inputMethodHints: Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                readOnly: account.busy
                errorText: page.attempted && !text.length ? qsTr("Enter your password.") :
                           page.serverError === "credentials" ? qsTr("Incorrect username or password.") : ""
                onEdited: page.editing = true
                onFocused: scroll.reveal(this)
                onAccepted: page.submit()
                previousField: username.field
                nextField: submitButton
            }

            Text {
                Layout.fillWidth: true
                visible: page.verifying
                text: qsTr("Enter the code from Telegram or VK.")
                font.pixelSize: 15
                color: "#BCBEC5"
                wrapMode: Text.Wrap
            }
            FogHubAuthField {
                id: code
                Layout.fillWidth: true
                visible: page.verifying
                label: qsTr("Confirmation code")
                inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                readOnly: account.busy
                errorText: page.attempted && !text.trim() ? qsTr("Enter the confirmation code.") :
                           page.serverError === "code" ? qsTr("Incorrect confirmation code.") : ""
                onEdited: page.editing = true
                onFocused: scroll.reveal(this)
                onAccepted: page.submit()
                nextField: submitButton
            }

            RowLayout {
                Layout.fillWidth: true
                visible: page.restoring && account.busy
                spacing: 10
                BusyIndicator { running: parent.visible; Layout.preferredWidth: 30; Layout.preferredHeight: 30 }
                Text {
                    text: qsTr("Restoring sign-in…")
                    color: "#BCBEC5"
                    font.pixelSize: 15
                }
            }
            Text {
                Layout.fillWidth: true
                visible: text.length > 0
                text: page.errorMessage(page.serverError)
                color: "#FF958D"
                font.pixelSize: 14
                wrapMode: Text.Wrap
            }
            FogHubButton {
                id: submitButton
                Layout.fillWidth: true
                Layout.preferredHeight: 46
                visible: page.signingIn || page.verifying
                enabled: !account.busy
                opacity: enabled ? 1 : 0.65
                accent: true
                text: page.verifying ? (account.busy ? qsTr("Confirming…") : qsTr("Confirm")) :
                                       (account.busy ? qsTr("Signing in…") : qsTr("Sign in"))
                onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                onClicked: page.submit()
                KeyNavigation.up: page.verifying ? code.field : password.field
                KeyNavigation.down: page.verifying ? cancelButton : registerLink
            }
            FogHubButton {
                id: registerLink
                objectName: "profileLink_register"
                Layout.fillWidth: true
                visible: page.signingIn
                enabled: !account.busy
                text: qsTr("Create an account")
                onClicked: page.openForm(this, "register")
                onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                KeyNavigation.up: submitButton
                KeyNavigation.down: recoverLink
            }
            FogHubButton {
                id: recoverLink
                objectName: "profileLink_recover"
                Layout.fillWidth: true
                visible: page.signingIn
                enabled: !account.busy
                text: qsTr("Recover password")
                onClicked: page.openForm(this, "recover")
                onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                KeyNavigation.up: registerLink
            }
            FogHubButton {
                id: cancelButton
                Layout.fillWidth: true
                visible: page.verifying
                text: qsTr("Return to sign in")
                onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                onClicked: account.cancelCode()
                KeyNavigation.up: submitButton
            }

            GridLayout {
                Layout.fillWidth: true
                visible: page.signedIn || page.restoring
                columns: page.sideBySide ? 2 : 1
                rowSpacing: 16
                columnSpacing: 24
                ColumnLayout {
                    Layout.alignment: Qt.AlignTop
                    Layout.minimumWidth: 0
                    Layout.fillWidth: true
                    Layout.preferredWidth: page.sideBySide ? (form.width - 24) * 0.35 : form.width
                    spacing: 16
                    Keys.onRightPressed: function(event) {
                        if (page.sideBySide && page.historyEntry) page.historyEntry.forceActiveFocus(Qt.TabFocusReason)
                        else event.accepted = false
                    }
                    AbstractButton {
                        id: balance
                        Layout.fillWidth: true
                        Layout.preferredHeight: balanceText.implicitHeight + 36
                        visible: page.signedIn
                        text: qsTr("Balance")
                        hoverEnabled: true
                        activeFocusOnTab: true
                        Accessible.name: text + " " + amount.text
                        onClicked: {
                            page.profileEntry = balance
                            stackView.push("qrc:/gui/FogHubBalance.qml", {account: account})
                        }
                        onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                        Keys.onReturnPressed: clicked()
                        Keys.onEnterPressed: clicked()
                        KeyNavigation.down: editProfile
                        background: Image {
                            source: "../res/foghub_profile_balance.svg"
                            fillMode: Image.Stretch
                            sourceSize.width: Math.max(1, Math.round(width))
                            sourceSize.height: Math.max(1, Math.round(height))
                            Rectangle {
                                anchors.fill: parent
                                color: "transparent"
                                radius: 10
                                border.color: "#83EACE"
                                border.width: balance.activeFocus ? 2 : balance.hovered ? 1 : 0
                            }
                        }
                        Column {
                            id: balanceText
                            x: 20
                            width: Math.max(0, parent.width - 72)
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 3
                            Text {
                                text: balance.text
                                color: "#83EACE"
                                font.pixelSize: 16
                            }
                            Text {
                                id: amount
                                width: parent.width
                                text: qsTr("%1 ₽").arg((Number(account.balanceKopecks) / 100).toLocaleString(
                                                           Qt.locale(), 'f', account.balanceKopecks % 100 ? 2 : 0))
                                color: "#FFFFFF"
                                font.pixelSize: page.width < 600 ? 32 : 39
                                font.weight: Font.DemiBold
                                wrapMode: Text.Wrap
                            }
                        }
                        Text {
                            anchors.right: parent.right
                            anchors.rightMargin: 20
                            anchors.verticalCenter: parent.verticalCenter
                            text: "›"
                            font.pixelSize: 28
                            color: "#FFFFFF"
                            Accessible.ignored: true
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: links.implicitHeight
                        radius: 10
                        color: page.signedIn ? "#282B31" : "transparent"
                        ColumnLayout {
                            id: links
                            width: parent.width
                            spacing: 0
                            FogHubProfileLink {
                                visible: page.signedIn
                                id: editProfile
                                objectName: "profileLink_profile"
                                text: qsTr("Edit profile")
                                leadingIcon: "../res/foghub_profile_edit.svg"
                                onClicked: page.openForm(this, "profile")
                                onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                                KeyNavigation.up: balance
                                KeyNavigation.down: notifications
                            }
                            FogHubProfileLink {
                                visible: page.signedIn
                                id: notifications
                                objectName: "profileLink_notifications"
                                text: qsTr("Notifications")
                                leadingIcon: "../res/foghub_profile_bell.svg"
                                onClicked: page.openForm(this, "notifications")
                                onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                                KeyNavigation.up: editProfile
                                KeyNavigation.down: actions.itemAt(0)
                            }
                            Repeater {
                                id: actions
                                model: 2
                                FogHubButton {
                                    id: action
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: Math.max(50, contentItem.implicitHeight + 20)
                                    visible: index === 1 || !page.restoring || !account.busy
                                    enabled: index === 1 || !account.busy
                                    opacity: enabled ? 1 : 0.65
                                    text: index === 1 ? qsTr("Sign out on this device") :
                                          page.restoring ? qsTr("Try again") :
                                          account.busy ? qsTr("Refreshing profile…") : qsTr("Refresh profile")
                                    onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
                                    onClicked: {
                                        if (index === 0) {
                                            account.refresh()
                                            if (recent.item) recent.item.refresh()
                                        } else account.logout()
                                    }
                                    KeyNavigation.up: index === 1 ? actions.itemAt(0) : page.signedIn ? notifications : null
                                    KeyNavigation.down: index === 0 ? actions.itemAt(1) : !page.sideBySide ? page.historyEntry : null
                                    background: Rectangle {
                                        radius: 8
                                        color: action.hovered || action.activeFocus ? "#282B31" : "transparent"
                                        border.color: "#83EACE"
                                        border.width: action.activeFocus ? 2 : 0
                                        Rectangle {
                                            visible: page.signedIn && index === 0 && !action.activeFocus
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.bottom: parent.bottom
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 12
                                            height: 1
                                            color: "#50545C"
                                        }
                                    }
                                    contentItem: RowLayout {
                                        spacing: 12
                                        Image {
                                            Layout.leftMargin: 12
                                            Layout.preferredWidth: 22
                                            Layout.preferredHeight: 22
                                            source: index === 0 ? "../res/foghub_profile_refresh.svg" : "../res/foghub_profile_logout.svg"
                                        }
                                        Text {
                                            Layout.fillWidth: true
                                            Layout.rightMargin: 12
                                            text: action.text
                                            font.pixelSize: 16
                                            font.weight: Font.Medium
                                            color: "#FFFFFF"
                                            wrapMode: Text.Wrap
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                Loader {
                    id: recent
                    Layout.alignment: Qt.AlignTop
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    Layout.preferredWidth: page.sideBySide ? (form.width - 24) * 0.65 : form.width
                    active: page.signedIn && !page.returnAfterSignIn
                    visible: active
                    source: "FogHubRecentSessions.qml"
                    onLoaded: {
                        item.formatter = page
                        item.account = page.account
                    }
                    Connections {
                        target: recent.item
                        function onControlFocused(control) { scroll.reveal(control) }
                        function onSessionRequested(session, historyModel) {
                            var id = session.id
                            page.profileEntry = Qt.binding(function() {
                                return recent.item ? recent.item.rowForSession(id) : balance
                            })
                            stackView.push("qrc:/gui/FogHubSessionDetail.qml", {
                                history: historyModel, sessionId: id, pcId: session.pc_id, fromProfile: true
                            })
                        }
                        function onHistoryRequested() {
                            page.profileEntry = page.historyEntry
                            stackView.push("qrc:/gui/FogHubHistory.qml", {account: page.account})
                        }
                    }
                    Keys.onLeftPressed: function(event) {
                        if (page.sideBySide) balance.forceActiveFocus(Qt.TabFocusReason)
                        else event.accepted = false
                    }
                    KeyNavigation.up: !page.sideBySide ? actions.itemAt(1) : null
                }
            }
        }
    }
}
