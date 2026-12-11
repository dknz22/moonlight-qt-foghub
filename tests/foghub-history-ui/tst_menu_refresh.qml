import QtQuick 2.9
import QtQuick.Controls 2.5
import QtQuick.Window 2.2
import QtTest 1.2
import FogHubAccount 1.0 as Accounts

Item {
    id: harness
    width: 900; height: 630
    Button {
        id: refresh
        text: "Refresh"
        enabled: navigation.currentItem && navigation.currentItem.menuRefreshEnabled === true
        onClicked: navigation.currentItem.refreshFromMenu()
        Keys.onReturnPressed: clicked()
    }
    StackView {
        id: navigation
        anchors.top: refresh.bottom
        anchors.bottom: parent.bottom
        width: parent.width
    }
    QtObject {
        id: stackView
        function push(path, options) {
            return navigation.push(Qt.resolvedUrl("../../app/gui/" + path.split("/").pop()), options)
        }
        function pop() {return navigation.pop()}
    }
    TestCase {
        name: "RefreshFromMenu"
        when: windowShown
        function sizes() {return [{tag:"wide",width:900,mouse:true},{tag:"narrow",width:360,mouse:false}]}
        function open(file, data) {
            harness.Window.window.width = harness.width = data.width
            harness.Window.window.height = harness.height = data.width === 360 ? 445 : 630
            var page = stackView.push(file,{account: Accounts.FogHubAccount})
            tryCompare(refresh,"enabled",true)
            return page
        }
        function trigger(mouse) {
            verify(refresh.enabled)
            if (mouse) mouseClick(refresh)
            else {refresh.forceActiveFocus(Qt.TabFocusReason); keyClick(Qt.Key_Return)}
        }
        function listIn(root) {
            if (root.positionViewAtIndex && root.currentIndex !== undefined) return root
            for (var i=0;i<root.children.length;++i) {
                var match=listIn(root.children[i])
                if (match) return match
            }
            return null
        }
        function cleanup() {
            navigation.clear(StackView.Immediate)
            Accounts.FogHubAccount.state="signedIn"
            Accounts.FogHubAccount.busy=false
        }
        function test_sessions_data() {return sizes()}
        function test_sessions(data) {
            var page=open("FogHubHistory.qml",data), api=findChild(page,"historyStub")
            var records=[]
            for (var i=0;i<58;++i) records.push({id:900-i,pc_id:17,pc_name:"Test PC",status:2})
            api.suppliedRows=records
            page.applyFilters({status:2,pc_id:17})
            page.goToPage(2)
            var list=listIn(page)
            list.currentIndex=13
            list.positionViewAtIndex(12,ListView.Beginning)
            var y=list.contentY, selected=page.displayedRows[list.currentIndex].id
            api.deferLoads=true
            var n=api.pageLoads
            trigger(data.mouse)
            compare(api.pageLoads,n+1)
            compare(api.pendingPage,2)
            compare(api.lastFilters.status,2)
            compare(api.lastFilters.pc_id,17)
            verify(!refresh.enabled)
            page.refreshFromMenu()
            compare(api.pageLoads,n+1)
            api.finishPage()
            compare(page.displayedRows[list.currentIndex].id,selected)
            fuzzyCompare(list.contentY,y,2)
            page.openSession(13)
            var detail=navigation.currentItem
            tryCompare(navigation,"busy",false)
            verify(!refresh.enabled)
            api.finishDetail()
            tryCompare(refresh,"enabled",true)
            n=api.detailLoads
            trigger(data.mouse)
            compare(api.detailLoads,n+1)
            compare(api.pendingDetail.id,selected)
            compare(api.pendingDetail.pc,17)
            detail.refreshFromMenu()
            compare(api.detailLoads,n+1)
            api.finishDetail()
            tryCompare(refresh,"enabled",true)
            Accounts.FogHubAccount.state="signedOut"
            verify(!refresh.enabled)
        }
        function test_walletAndPlans_data() {return sizes()}
        function test_walletAndPlans(data) {
            var balance=open("FogHubBalance.qml",data), wallet=findChild(balance,"walletStub")
            var records=[]
            for (var i=0;i<54;++i) records.push({id:900-i,type:1,value:1500})
            wallet.suppliedOperations=records
            balance.operationType=1
            balance.operationDateFilter="2026-12-09"
            balance.goToPage(2)
            var list=listIn(balance)
            list.currentIndex=7
            var selected=balance.displayedRows[7].id
            wallet.deferOperations=true
            var n=wallet.operationsCalls
            Accounts.FogHubAccount.balanceKopecks=1
            Accounts.FogHubAccount.busy=true
            verify(!refresh.enabled)
            Accounts.FogHubAccount.busy=false
            trigger(data.mouse)
            compare(wallet.operationsCalls,n+1)
            compare(wallet.requestedType,1)
            compare(wallet.requestedDate,"2026-12-09")
            compare(wallet.requestedPage,2)
            compare(Accounts.FogHubAccount.balanceKopecks,12345)
            verify(!refresh.enabled)
            wallet.finishOperations()
            compare(balance.displayedRows[list.currentIndex].id,selected)
            balance.openPlans()
            var plans=navigation.currentItem
            tryCompare(navigation,"busy",false)
            plans.choose(73)
            var email=findChild(plans,"checkoutEmail")
            email.text="receipt@example.test"
            n=wallet.plansCalls
            wallet.availablePlans=wallet.availablePlans.slice().reverse()
            trigger(data.mouse)
            compare(wallet.plansCalls,n+1)
            compare(plans.selectedPlanId,73)
            compare(email.text,"receipt@example.test")
            wallet.plansBusy=true
            verify(!refresh.enabled)
            plans.refreshFromMenu()
            compare(wallet.plansCalls,n+1)
            wallet.plansBusy=false
            var states=["creating","ready","uncertain"]
            for (var j=0;j<states.length;++j) {
                wallet.checkoutState=states[j]
                verify(!refresh.enabled)
                plans.refreshFromMenu()
                compare(wallet.plansCalls,n+1)
            }
            wallet.checkoutState="idle"
            wallet.availablePlans=[{id:41,price:100,bonus:0,name:"",description:"",title:""}]
            trigger(data.mouse)
            tryCompare(plans,"selectedPlanId",-1)
            compare(wallet.createCalls,0)
            compare(wallet.openCalls,0)
        }
    }
}
