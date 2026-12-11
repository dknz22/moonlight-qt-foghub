import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Layouts 1.3
import FogHubAccessForm 1.0 as Backend

FogHubPage {
    id: page
    objectName: registering ? qsTr("Create account") : qsTr("Reset password")
    property string mode: "register"
    property var account
    property bool tokenEntry: false
    property Item signInTarget
    readonly property bool registering: mode === "register"
    readonly property bool sending: form.state === "sending"
    readonly property bool editing: form.state === "idle" || form.state === "error" || sending
    entryFocus: !editing ? (enterToken.visible ? enterToken : back) :
                tokenEntry ? token.field : login.field

    function clearSecrets() {
        password.field.clear()
        token.field.clear()
    }
    function leave() {
        var view = page.StackView.view
        if (view && view.currentItem === page && view.depth > 1) {
            if (signInTarget) view.pop(signInTarget)
            else view.pop()
        }
    }
    function openReset() {
        var view = page.StackView.view
        if (!view || view.busy || sending || view.currentItem !== page) return
        view.push(Qt.resolvedUrl("FogHubAccess.qml"), {mode:"recover", account:page.account, tokenEntry:true,
                  signInTarget:signInTarget || view.get(view.depth - 2)})
    }
    function submit() {
        if (!editing || sending || !account || account.busy || account.state !== "signedOut") return
        if (registering) form.registerUser(login.text, password.text, agree.checked, referral.text, region.text, onlyFh.checked)
        else if (tokenEntry) form.changePassword(token.text, password.text)
        else form.requestLink(login.text)
    }
    function fieldError(key) {
        if (form.state !== "error" || form.errorField !== key) return ""
        if (form.error === "length") return qsTr("Use 8 to 20 characters.")
        if (form.error === "integer") return qsTr("Enter a whole number.")
        if (form.error === "agreement") return qsTr("Accept the rules to create an account.")
        if (form.error === "token") return qsTr("Paste the reset token from your recovery message.")
        if (form.error === "required") return qsTr("Enter your username.")
        if (key === "login") return qsTr("FogHub did not accept this username.")
        if (key === "token") return qsTr("FogHub did not accept this reset token.")
        return qsTr("Check this value and try again.")
    }
    function edited(key) {
        if (form.state === "error" && (!form.errorField || form.errorField === key)) form.reset()
    }
    function focusError() {
        if (!page.visible || form.state !== "error") return
        var target = ({login:login, password:password, token:token, align:agree,
                       referral:referral, region:region, only_fh:onlyFh})[form.errorField]
        if (target && target.visible) (target.field || target).forceActiveFocus(Qt.TabFocusReason)
    }
    function title() {
        if (form.state === "registered") return qsTr("Account created")
        if (form.state === "linkSent") return qsTr("Reset link requested")
        if (form.state === "passwordChanged") return qsTr("Password changed")
        if (form.state === "uncertain") return qsTr("Request unconfirmed")
        if (registering) return qsTr("Create account")
        return tokenEntry ? qsTr("Set new password") : qsTr("Reset password")
    }
    function explanation() {
        if (form.state === "registered") return qsTr("Sign in with your new username and password.")
        if (form.state === "linkSent") return qsTr("Check Telegram or VK for the reset link.")
        if (form.state === "passwordChanged") return qsTr("Sign in with your new password.")
        if (form.state === "uncertain") {
            if (registering) return qsTr("Registration may have completed. Try signing in before creating another account.")
            if (tokenEntry) return qsTr("Your password may have changed. Try signing in with the new password.")
            return qsTr("Check Telegram or VK before requesting another reset link.")
        }
        if (!registering && !tokenEntry) return qsTr("FogHub sends a password reset link to the Telegram or VK account linked to your profile.")
        if (tokenEntry) return qsTr("Paste the link or token from your recovery message.")
        return ""
    }

    Backend.FogHubAccessForm {
        id: form
        objectName: "accessBackend"
        account: page.account
        onChanged: {
            if (state === "error") Qt.callLater(page.focusError)
            if (state === "authenticated" || state === "challenge") Qt.callLater(page.leave)
            if (state !== "idle" && state !== "sending" && state !== "error") {
                page.clearSecrets()
                scroll.contentY = 0
                Qt.callLater(function() {
                    if (page.visible && page.entryFocus) page.entryFocus.forceActiveFocus(Qt.TabFocusReason)
                })
            }
        }
    }
    StackView.onDeactivating: {
        page.clearSecrets()
        if (sending) form.reset()
    }

    Flickable {
        id: scroll
        anchors.fill: parent
        clip: true
        contentWidth: width
        contentHeight: box.height + 2 * page.gutter
        boundsBehavior: Flickable.StopAtBounds
        ScrollBar.vertical: ScrollBar {}
        function reveal(item) {
            var y = item.mapToItem(contentItem, 0, 0).y
            if (y < contentY + 6) contentY = Math.max(0, y - 10)
            else if (y + item.height + 6 > contentY + height)
                contentY = Math.max(0, Math.min(contentHeight - height, y + item.height + 10 - height))
        }
        ColumnLayout {
            id: box
            anchors.horizontalCenter: parent.horizontalCenter
            y: page.gutter
            width: Math.min(480, page.bodyWidth)
            spacing: 13
            Text {
                Layout.fillWidth: true
                text: page.title()
                textFormat: Text.PlainText
                color: "#FFFFFF"
                font.pixelSize: page.width < 600 ? 26 : 31
                font.weight: Font.Bold
                wrapMode: Text.Wrap
            }
            Text {
                Layout.fillWidth: true
                text: page.explanation()
                visible: text.length > 0
                textFormat: Text.PlainText
                color: "#BCBEC5"
                font.pixelSize: 15
                wrapMode: Text.Wrap
            }
            FogHubAuthField {
                id: login
                objectName: "accessLogin"
                Layout.fillWidth: true
                visible: page.editing && !page.tokenEntry
                label: qsTr("Username")
                inputMethodHints: Qt.ImhNoAutoUppercase | Qt.ImhNoPredictiveText
                readOnly: page.sending
                errorText: page.fieldError("login")
                nextField: page.registering ? password.field : submitButton
                onFocused: scroll.reveal(this)
                onEdited: page.edited("login")
                onAccepted: if (page.registering) password.field.forceActiveFocus(Qt.TabFocusReason); else page.submit()
            }
            FogHubAuthField {
                id: token
                objectName: "accessToken"
                Layout.fillWidth: true
                visible: page.editing && page.tokenEntry
                label: qsTr("Reset link or token")
                echoMode: TextInput.Password
                inputMethodHints: Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                readOnly: page.sending
                errorText: page.fieldError("token")
                nextField: password.field
                onFocused: scroll.reveal(this)
                onEdited: page.edited("token")
                onAccepted: password.field.forceActiveFocus(Qt.TabFocusReason)
            }
            FogHubAuthField {
                id: password
                objectName: "accessPassword"
                Layout.fillWidth: true
                visible: page.editing && (page.registering || page.tokenEntry)
                label: page.registering ? qsTr("Password") : qsTr("New password")
                echoMode: TextInput.Password
                inputMethodHints: Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                readOnly: page.sending
                errorText: page.fieldError("password")
                previousField: page.registering ? login.field : token.field
                nextField: page.registering ? terms : submitButton
                onFocused: scroll.reveal(this)
                onEdited: page.edited("password")
                onAccepted: if (page.registering) agree.forceActiveFocus(Qt.TabFocusReason); else page.submit()
            }
            Text {
                Layout.fillWidth: true
                visible: password.visible && !password.errorText
                text: qsTr("Use 8 to 20 characters.")
                color: "#BCBEC5"
                font.pixelSize: 14
                wrapMode: Text.Wrap
            }
            FogHubButton {
                id: terms
                objectName: "accessTerms"
                Layout.fillWidth: true
                visible: page.editing && page.registering
                enabled: !page.sending
                text: qsTr("Read registration terms")
                KeyNavigation.up: password.field
                KeyNavigation.down: agree
                onClicked: Qt.openUrlExternally("https://foghub.ru/site/reg#user-align")
                onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
            }
            CheckBox {
                id: agree
                objectName: "accessAgree"
                Layout.fillWidth: true
                visible: page.editing && page.registering
                enabled: !page.sending
                text: qsTr("I accept the FogHub user agreement, offer, and personal data policy.")
                activeFocusOnTab: true
                KeyNavigation.up: terms
                KeyNavigation.down: referral.field
                contentItem: Text {
                    leftPadding: agree.indicator.width + agree.spacing
                    text: agree.text
                    color: "#FFFFFF"
                    font.pixelSize: 15
                    wrapMode: Text.Wrap
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle {
                    color: "transparent"
                    radius: 8
                    border.width: agree.activeFocus ? 2 : 0
                    border.color: "#83EACE"
                }
                Keys.onReturnPressed: toggle()
                Keys.onEnterPressed: toggle()
                onCheckedChanged: page.edited("align")
                onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
            }
            Text {
                Layout.fillWidth: true
                text: page.fieldError("align")
                visible: text.length > 0
                color: "#FF958D"
                wrapMode: Text.Wrap
            }
            Text {
                Layout.fillWidth: true
                visible: page.editing && page.registering
                text: qsTr("Optional details")
                color: "#FFFFFF"
                font.pixelSize: 18
                font.weight: Font.DemiBold
                wrapMode: Text.Wrap
            }
            FogHubAuthField {
                id: referral
                objectName: "accessReferral"
                Layout.fillWidth: true
                visible: page.editing && page.registering
                label: qsTr("Referral code or promo nickname")
                readOnly: page.sending
                errorText: page.fieldError("referral")
                previousField: agree
                nextField: region.field
                onFocused: scroll.reveal(this)
                onEdited: page.edited("referral")
                onAccepted: region.field.forceActiveFocus(Qt.TabFocusReason)
            }
            FogHubAuthField {
                id: region
                objectName: "accessRegion"
                Layout.fillWidth: true
                visible: page.editing && page.registering
                label: qsTr("Region ID")
                inputMethodHints: Qt.ImhPreferNumbers
                readOnly: page.sending
                errorText: page.fieldError("region")
                previousField: referral.field
                nextField: onlyFh
                onFocused: scroll.reveal(this)
                onEdited: page.edited("region")
                onAccepted: onlyFh.forceActiveFocus(Qt.TabFocusReason)
            }
            CheckBox {
                id: onlyFh
                objectName: "accessOnlyFh"
                Layout.fillWidth: true
                visible: page.editing && page.registering
                enabled: !page.sending
                checked: true
                text: qsTr("Hide MTS Fogplay")
                activeFocusOnTab: true
                KeyNavigation.up: region.field
                KeyNavigation.down: submitButton
                Keys.onReturnPressed: toggle()
                Keys.onEnterPressed: toggle()
                onCheckedChanged: page.edited("only_fh")
                onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
            }
            Text {
                Layout.fillWidth: true
                visible: text.length > 0
                text: {
                    if (form.state !== "error") return ""
                    if (form.errorField === "only_fh") return page.fieldError("only_fh")
                    if (form.errorField) return ""
                    if (form.error === "limited") return qsTr("Too many requests. Try again later.")
                    return qsTr("FogHub could not accept this request. Check the form and try again.")
                }
                color: "#FF958D"
                font.pixelSize: 14
                wrapMode: Text.Wrap
            }
            FogHubButton {
                id: submitButton
                objectName: "accessSubmit"
                Layout.fillWidth: true
                visible: page.editing
                enabled: !page.sending && page.account && !page.account.busy && page.account.state === "signedOut"
                accent: true
                text: page.sending ? qsTr("Sending…") : page.registering ? qsTr("Create account") :
                      page.tokenEntry ? qsTr("Set new password") : qsTr("Send reset link")
                KeyNavigation.up: page.registering ? onlyFh : page.tokenEntry ? password.field : login.field
                KeyNavigation.down: enterToken.visible ? enterToken : null
                onClicked: page.submit()
                onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
            }
            FogHubButton {
                id: enterToken
                objectName: "accessEnterToken"
                Layout.fillWidth: true
                visible: !page.registering && !page.tokenEntry
                enabled: !page.sending
                accent: !page.editing
                text: qsTr("Use a reset link or token")
                KeyNavigation.up: submitButton.visible ? submitButton : null
                KeyNavigation.down: back.visible ? back : null
                onClicked: page.openReset()
                onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
            }
            FogHubButton {
                id: back
                objectName: "accessReturn"
                Layout.fillWidth: true
                visible: !page.editing
                accent: !enterToken.visible
                text: qsTr("Return to sign in")
                KeyNavigation.up: enterToken.visible ? enterToken : null
                onClicked: page.leave()
                onActiveFocusChanged: if (activeFocus) scroll.reveal(this)
            }
        }
    }
}
