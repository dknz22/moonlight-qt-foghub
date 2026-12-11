import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Window 2.2
import QtTest 1.2

Item {
    id: harness
    width: 900; height: 630
    QtObject { id: user; property string state: "signedIn" }
    QtObject { id: otherUser; property string state: "signedIn" }
    StackView {
        id: stackView
        anchors.fill: parent
        initialItem: Item {}
        Keys.onEscapePressed: pop()
        Keys.onBackPressed: pop()
    }
    TestCase {
        name: "SettingsRoute"
        when: windowShown
        function ctrl(root, name) {
            var item = findChild(root, name)
            verify(!!item, name)
            return item
        }
        function sizes() { return [{tag:"wide",width:900,mouse:true},{tag:"narrow",width:360,mouse:false}] }
        function open(mode,data) {
            harness.Window.window.width = harness.width = data.width
            harness.Window.window.height = harness.height = data.width===360 ? 445 : 630
            var page = stackView.push(Qt.resolvedUrl("../../app/gui/FogHubSettings.qml"), {account:user,mode:mode})
            verify(!!page)
            var api = ctrl(page,"settingsController")
            tryCompare(api,"loads",1)
            api.receive()
            tryCompare(page,"editable",true)
            return {page:page,api:api}
        }
        function press(item, mouse) {
            item.forceActiveFocus(Qt.TabFocusReason)
            verify(item.enabled && item.visible,item.objectName)
            harness.update()
            waitForRendering(harness)
            if (mouse) mouseClick(item)
            else keyClick(Qt.Key_Return)
        }
        function setText(item, text) {
            item.forceActiveFocus(Qt.TabFocusReason)
            item.selectAll()
            if (!text.length) keyClick(Qt.Key_Backspace)
            for (var i=0;i<text.length;++i) keyClick(text[i])
        }
        function cleanup() {
            if (stackView.depth>1) stackView.pop(null,StackView.Immediate)
            user.state="signedIn"
            tryCompare(stackView,"depth",1)
        }
        function test_profile_data() {return sizes()}
        function test_profile(data) {
            var route=open("profile",data), page=route.page,api=route.api
            var region=ctrl(page,"settingsRegion"),interval=ctrl(page,"settingsInterval"),secret=ctrl(page,"settingsPassword")
            var resume=ctrl(page,"settings_resume"),save=ctrl(page,"settingsSave")
            tryCompare(region,"activeFocus",true)
            compare(region.text,"61")
            compare(interval.text,"3")
            verify(resume.checked)
            compare(secret.echoMode,TextInput.Password)
            setText(region,"")
            setText(interval,"1.5")
            press(resume,data.mouse)
            compare(resume.checked,false)
            compare(api.writes,0)
            press(save,data.mouse)
            compare(api.writes,1)
            compare(api.lastDraft.region,"")
            compare(api.lastDraft.interval,"1.5")
            compare(api.lastDraft.resume,false)
            verify(!api.lastDraft.hasOwnProperty("password"))
            verify(!save.enabled)
            api.reject("integer","interval")
            tryCompare(interval,"activeFocus",true)
            compare(region.text,"")
            compare(interval.text,"1.5")
            setText(interval,"9223372036854775807")
            setText(secret,"sample123")
            press(save,data.mouse)
            compare(api.lastDraft.interval,"9223372036854775807")
            compare(api.lastDraft.password,"sample123")
            api.reject("unconfirmed")
            tryCompare(secret,"text","")
            press(ctrl(page,"settingsRetry"),data.mouse)
            api.receive({region:"78",interval:"12",resume:true,only_fh:true,with_2fa:true})
            compare(interval.text,"9223372036854775807")
            compare(region.text,"")
            verify(ctrl(page,"settings_only_fh").checked)
            compare(resume.checked,false)
            compare(api.writes,2)
            press(save,data.mouse)
            verify(!api.lastDraft.hasOwnProperty("password"))
            api.finish()
            tryCompare(stackView,"depth",1)
        }
        function test_notificationGroups_data() {return sizes()}
        function test_notificationGroups(data) {
            var route=open("notifications",data), page=route.page,api=route.api
            var keys=["notify_favorite_pc","notify_favorite_game","notify_save","notify_cloud_save","notify_session","notify_pc_offline"]
            var first=ctrl(page,"settings_"+keys[0])
            tryCompare(first,"activeFocus",true)
            for (var i=0;i<keys.length;++i) {
                var button=ctrl(page,"settings_"+keys[i])
                if (!data.mouse) tryCompare(button,"activeFocus",true)
                press(button,data.mouse)
                if (!data.mouse) keyClick(Qt.Key_Down)
            }
            compare(api.writes,0)
            press(ctrl(page,"settingsSave"),data.mouse)
            compare(Object.keys(api.lastDraft).length,6)
            compare(api.lastDraft.notify_favorite_pc,false)
            compare(api.lastDraft.notify_favorite_game,true)
            compare(api.lastDraft.notify_save,true)
            compare(api.lastDraft.notify_cloud_save,false)
            compare(api.lastDraft.notify_session,true)
            compare(api.lastDraft.notify_pc_offline,false)
            api.reject("validation","notify_session")
            tryCompare(ctrl(page,"settings_notify_session"),"activeFocus",true)
            keyClick(Qt.Key_Escape)
            tryCompare(stackView,"depth",1)
        }
        function test_discardOnLogoutAndBack() {
            var route=open("profile",{width:360}),page=route.page,api=route.api
            var secret=ctrl(page,"settingsPassword")
            setText(secret,"temporary")
            setText(ctrl(page,"settingsRegion"),"29")
            user.state="signedOut"
            tryCompare(secret,"text","")
            verify(!page.hasForm)
            verify(ctrl(page,"settingsSignIn").visible)
            api.saved()
            compare(stackView.depth,2)
            user.state="signedIn"
            tryCompare(api,"loads",2)
            api.receive()
            compare(ctrl(page,"settingsRegion").text,"61")
            compare(api.writes,0)
            press(ctrl(page,"settingsCancel"),false)
            tryCompare(stackView,"depth",1)
        }
        function test_reloadAfterLoadErrorAndAccountReplacement() {
            var page=stackView.push(Qt.resolvedUrl("../../app/gui/FogHubSettings.qml"), {account:user,mode:"profile"})
            var api=ctrl(page,"settingsController")
            tryCompare(api,"loads",1)
            api.reject("network")
            verify(!page.hasForm)
            var retry=ctrl(page,"settingsRetry")
            tryCompare(retry,"activeFocus",true)
            press(retry,false)
            compare(api.loads,2)
            api.receive()
            setText(ctrl(page,"settingsRegion"),"101")
            setText(ctrl(page,"settingsPassword"),"temporary")
            page.account=otherUser
            tryCompare(api,"loads",3)
            verify(!page.hasForm)
            compare(ctrl(page,"settingsPassword").text,"")
            api.receive({region:"78",interval:"",resume:false,only_fh:false,with_2fa:true})
            compare(ctrl(page,"settingsRegion").text,"78")
            compare(ctrl(page,"settingsInterval").text,"")
            compare(api.writes,0)
        }
    }
}
