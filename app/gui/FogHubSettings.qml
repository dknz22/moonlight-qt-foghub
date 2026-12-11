import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Layouts 1.3
import FogHubPreferences 1.0 as Backend

FogHubPage {
    id: page
    property var account
    property string mode: "profile"
    readonly property bool profile: mode === "profile"
    readonly property bool signedIn: !!account && account.state === "signedIn"
    readonly property bool activePage: StackView.status === StackView.Active
    readonly property bool hasForm: signedIn && Object.keys(original).length > 0
    readonly property bool editable: hasForm && preferences.state === "ready"
    property var original: ({})
    property var draft: ({})
    property bool requested: false
    property bool awaitingSave: false
    property string errorCode
    property string errorField
    objectName: profile ? qsTr("Edit profile") : qsTr("Notifications")
    entryFocus: !signedIn ? signIn : retry.visible ? retry : editable ?
                    (profile ? region.field : favorites.firstControl) : cancel

    Backend.FogHubPreferences {
        id: preferences
        account: page.account
        onChanged: {
            if (!page.signedIn || !page.requested) return
            page.errorCode = error
            page.errorField = errorField
            if (state === "ready" && Object.keys(values).length) page.syncValues(values)
            if (error === "session") {
                page.discard()
                page.errorCode = "session"
                return
            }
            if (error === "unconfirmed") password.field.clear()
            if (error && page.awaitingSave) {
                page.awaitingSave = false
                Qt.callLater(page.focusError)
            }
        }
        onSaved: {
            if (page.awaitingSave && page.activePage && page.signedIn) {
                page.awaitingSave = false
                password.field.clear()
                stackView.pop()
            }
        }
    }

    function discard() {
        original = ({})
        draft = ({})
        requested = awaitingSave = false
        errorField = errorCode = ""
        if (password) password.field.clear()
        if (scroll) scroll.contentY = 0
    }
    function ensureLoaded() {
        if (activePage && signedIn && !requested) {
            requested = true
            preferences.load(mode)
        }
    }
    onAccountChanged: { discard(); Qt.callLater(ensureLoaded) }
    onModeChanged: { discard(); Qt.callLater(ensureLoaded) }
    onSignedInChanged: { discard(); Qt.callLater(ensureLoaded) }
    StackView.onActivated: Qt.callLater(ensureLoaded)
    StackView.onDeactivating: discard()
    onActivePageChanged: if (activePage) Qt.callLater(ensureLoaded)

    function syncValues(latest) {
        var merged = {}
        Object.keys(latest).forEach(function(key) {
            merged[key] = original.hasOwnProperty(key) && draft[key] !== original[key] ? draft[key] : latest[key]
        })
        original = Object.assign({}, latest)
        draft = merged
    }
    function edit(key, value) {
        if (!editable) return
        var next = Object.assign({}, draft)
        next[key] = value
        draft = next
        if (errorField === key) errorField = errorCode = ""
    }
    function save() {
        if (!editable || awaitingSave || !activePage) return
        var values = Object.assign({}, draft)
        if (profile && password.text.length) values.password = password.text
        awaitingSave = true
        preferences.save(values)
    }
    function focusError() {
        if (!activePage) return
        var target = errorField === "region" ? region.field : errorField === "interval" ? interval.field :
                     errorField === "password" ? password.field : profile ? options.controlFor(errorField) :
                     favorites.controlFor(errorField) || saves.controlFor(errorField) || sessions.controlFor(errorField)
        if (!target) target = retry.visible ? retry : saveButton
        if (target.enabled && target.visible) target.forceActiveFocus(Qt.TabFocusReason)
    }
    function message(code) {
        switch (code) {
        case "required": return qsTr("Enter a value.")
        case "integer": return qsTr("Enter a whole number.")
        case "passwordLength": return qsTr("Use 8 to 20 characters.")
        case "validation": return qsTr("FogHub could not accept this value.")
        case "session": return qsTr("Sign in again to change these settings.")
        case "forbidden": return qsTr("This account cannot change these settings.")
        case "limited": return qsTr("Too many requests. Try again later.")
        case "network": return qsTr("Couldn’t reach FogHub. Check your connection and try again.")
        case "invalid": return qsTr("FogHub returned incomplete settings. Try again later.")
        case "unconfirmed": return qsTr("FogHub hasn’t confirmed the save. Reload the settings to check what changed.")
        case "service": return qsTr("FogHub is unavailable. Try again later.")
        default: return code ? qsTr("Couldn’t load or save these settings.") : ""
        }
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.leftMargin: page.gutter
        anchors.rightMargin: page.gutter
        anchors.bottomMargin: Math.min(page.gutter, 16)
        spacing: 10
        Flickable {
            id: scroll
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: width
            contentHeight: form.height + 2 * form.y
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}
            function reveal(item) {
                if (!item || !item.visible) return
                var top = item.mapToItem(contentItem, 0, 0).y
                if (top < contentY + 4) contentY = Math.max(0, top - 4)
                else if (top + item.height > contentY + height - 4)
                    contentY = Math.min(contentHeight - height, top + item.height + 4 - height)
            }
            ColumnLayout {
                id: form
                width: Math.min(640, scroll.width - (scroll.contentHeight > scroll.height ? 8 : 0))
                anchors.horizontalCenter: parent.horizontalCenter
                y: Math.min(page.gutter, 20)
                spacing: 15
                FogHubAuthField {
                    id: region
                    Layout.fillWidth: true
                    visible: page.profile && page.hasForm
                    enabled: page.editable
                    label: qsTr("Region ID")
                    field.objectName: "settingsRegion"
                    text: page.draft.region || ""
                    inputMethodHints: Qt.ImhFormattedNumbersOnly
                    errorText: page.errorField === "region" ? page.message(page.errorCode) : ""
                    nextField: options.firstControl
                    onEdited: page.edit("region", text)
                    onAccepted: if (nextField) nextField.forceActiveFocus(Qt.TabFocusReason)
                    onFocused: scroll.reveal(region)
                }
                FogHubPreferenceGroup {
                    id: options
                    Layout.fillWidth: true
                    visible: page.profile && page.hasForm
                    enabled: page.editable
                    fields: [{key:"resume", label:qsTr("Enable Resume in Moonlight")},
                             {key:"only_fh", label:qsTr("Hide MTS Fogplay")},
                             {key:"with_2fa", label:qsTr("Require a sign-in code when Telegram or VK is linked")}]
                    values: page.draft
                    errorField: page.errorField
                    errorText: page.message(page.errorCode)
                    previousField: region.field
                    nextField: interval.field
                    onEdited: function(key, value) { page.edit(key, value) }
                    onFocused: function(item) { scroll.reveal(item) }
                }
                FogHubAuthField {
                    id: interval
                    Layout.fillWidth: true
                    visible: page.profile && page.hasForm
                    enabled: page.editable
                    label: qsTr("Plugin refresh interval")
                    field.objectName: "settingsInterval"
                    field.Accessible.name: qsTr("Plugin refresh interval in minutes")
                    field.rightPadding: units.width + 22
                    text: page.draft.interval || ""
                    inputMethodHints: Qt.ImhFormattedNumbersOnly
                    errorText: page.errorField === "interval" ? page.message(page.errorCode) : ""
                    previousField: options.lastControl
                    nextField: password.field
                    onEdited: page.edit("interval", text)
                    onAccepted: nextField.forceActiveFocus(Qt.TabFocusReason)
                    onFocused: scroll.reveal(interval)
                    Text {
                        id: units
                        parent: interval.field
                        anchors.right: parent.right
                        anchors.rightMargin: 13
                        anchors.verticalCenter: parent.verticalCenter
                        text: qsTr("min")
                        color: "#BCBEC5"
                        font.pixelSize: 15
                    }
                }
                FogHubAuthField {
                    id: password
                    Layout.fillWidth: true
                    visible: page.profile && page.hasForm
                    enabled: page.editable
                    label: qsTr("New password (optional)")
                    field.objectName: "settingsPassword"
                    echoMode: TextInput.Password
                    inputMethodHints: Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                    errorText: page.errorField === "password" ? page.message(page.errorCode) : ""
                    previousField: interval.field
                    nextField: saveButton
                    onEdited: if (page.errorField === "password") page.errorField = page.errorCode = ""
                    onAccepted: saveButton.forceActiveFocus(Qt.TabFocusReason)
                    onFocused: scroll.reveal(password)
                }
                FogHubPreferenceGroup {
                    id: favorites
                    Layout.fillWidth: true
                    visible: !page.profile && page.hasForm
                    enabled: page.editable
                    title: qsTr("Favorites")
                    fields: [{key:"notify_favorite_pc", label:qsTr("Favorite PCs")},
                             {key:"notify_favorite_game", label:qsTr("Favorite games")}]
                    values: page.draft
                    errorField: page.errorField
                    errorText: page.message(page.errorCode)
                    nextField: saves.firstControl
                    onEdited: function(key, value) { page.edit(key, value) }
                    onFocused: function(item) { scroll.reveal(item) }
                }
                FogHubPreferenceGroup {
                    id: saves
                    Layout.fillWidth: true
                    visible: !page.profile && page.hasForm
                    enabled: page.editable
                    title: qsTr("Saves")
                    fields: [{key:"notify_save", label:qsTr("Save checks")},
                             {key:"notify_cloud_save", label:qsTr("Cloud saves")}]
                    values: page.draft
                    errorField: page.errorField
                    errorText: page.message(page.errorCode)
                    previousField: favorites.lastControl
                    nextField: sessions.firstControl
                    onEdited: function(key, value) { page.edit(key, value) }
                    onFocused: function(item) { scroll.reveal(item) }
                }
                FogHubPreferenceGroup {
                    id: sessions
                    Layout.fillWidth: true
                    visible: !page.profile && page.hasForm
                    enabled: page.editable
                    title: qsTr("Sessions and PCs")
                    fields: [{key:"notify_session", label:qsTr("Session starts and ends")},
                             {key:"notify_pc_offline", label:qsTr("PC status reports to FogHub")}]
                    values: page.draft
                    errorField: page.errorField
                    errorText: page.message(page.errorCode)
                    previousField: saves.lastControl
                    nextField: saveButton
                    onEdited: function(key, value) { page.edit(key, value) }
                    onFocused: function(item) { scroll.reveal(item) }
                }
            }
        }
        Text {
            objectName: "settingsStatus"
            Layout.fillWidth: true
            Layout.maximumWidth: form.width
            Layout.alignment: Qt.AlignHCenter
            visible: !!text
            text: !page.signedIn ? page.message("session") :
                  preferences.state === "saving" ? qsTr("Saving changes…") :
                  preferences.state === "loading" ? qsTr("Loading settings…") :
                  !page.errorField ? page.message(page.errorCode) : ""
            color: page.errorCode ? "#F8BF55" : "#BCBEC5"
            font.pixelSize: 15
            wrapMode: Text.Wrap
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.maximumWidth: form.width
            Layout.alignment: Qt.AlignHCenter
            spacing: 8
            FogHubButton {
                id: cancel
                objectName: "settingsCancel"
                Layout.fillWidth: true
                text: qsTr("Back")
                onClicked: stackView.pop()
                Keys.onUpPressed: if (page.editable) (page.profile ? password.field : sessions.lastControl).forceActiveFocus(Qt.TabFocusReason)
                KeyNavigation.right: signIn.visible ? signIn : retry.visible ? retry : saveButton
            }
            FogHubButton {
                id: saveButton
                objectName: "settingsSave"
                Layout.fillWidth: true
                visible: page.hasForm && !retry.visible
                enabled: page.editable && !page.awaitingSave
                accent: true
                opacity: enabled ? 1 : 0.55
                text: qsTr("Save changes")
                onClicked: page.save()
                KeyNavigation.left: cancel
                KeyNavigation.up: page.profile ? password.field : sessions.lastControl
            }
            FogHubButton {
                id: retry
                objectName: "settingsRetry"
                Layout.fillWidth: true
                visible: page.signedIn && preferences.state === "error" && preferences.error !== "session"
                accent: true
                text: page.hasForm ? qsTr("Reload settings") : qsTr("Retry")
                onClicked: preferences.load(page.mode)
                KeyNavigation.left: cancel
            }
            FogHubButton {
                id: signIn
                objectName: "settingsSignIn"
                Layout.fillWidth: true
                visible: !page.signedIn
                accent: true
                text: qsTr("Sign in")
                onClicked: stackView.push("qrc:/gui/FogHubProfile.qml", {returnAfterSignIn: true})
                KeyNavigation.left: cancel
            }
        }
    }
}
