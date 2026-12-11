import QtQuick 2.9

QtObject {
    objectName: "walletStub"
    property var suppliedOperations: null
    property int requestedType: 0
    property string requestedDate: ""
    property bool deferOperations: false
    property int requestedPage: 0
    property var account
    property var operations: []
    property int currentPage: 0
    property int pageCount: 0
    property int totalCount: -1
    property bool operationsBusy: false
    property string operationsError: ""
    property var plans: []
    property bool plansBusy: false
    property string plansError: ""
    property string checkoutState: "idle"
    property int checkoutAmount: 0
    property string checkoutProvider: ""
    property int createCalls: 0
    property int openCalls: 0
    property int operationsCalls: 0
    property int plansCalls: 0
    property var submittedPlanId
    property string submittedEmail
    property bool browserAvailable: true
    property var availablePlans: [{id: 41, price: 100, bonus: 0, name: "", description: "", title: ""},
                                  {id: 73, price: 500, bonus: 50, name: "", description: "", title: ""}]
    function loadOperations(page, type, date) {
        operationsCalls++
        requestedType = type
        requestedDate = date
        requestedPage = page
        if (deferOperations) {
            operationsBusy = true
            return
        }
        finishOperations()
    }

    function finishOperations() {
        var page = requestedPage
        if (suppliedOperations !== null) {
            totalCount = suppliedOperations.length
            pageCount = Math.ceil(totalCount / 24)
            currentPage = Math.min(page, Math.max(1, pageCount))
            operations = suppliedOperations.slice((currentPage - 1) * 24, currentPage * 24)
            operationsBusy = false
            return
        }
        operations = [{id: 17, type: 1, type_text: "Top-up", date_in: "07.12.2026 10:11:12",
                       value: 12050, description: "Test deposit", session_id: null, session_price: null}]
        currentPage = page
        pageCount = 1
        totalCount = 1
        operationsBusy = false
    }
    function loadPlans() {
        plansCalls++
        plans = availablePlans
    }

    function createCheckout(planId, email) {
        createCalls++
        submittedPlanId = planId
        submittedEmail = email
        checkoutState = "creating"
    }

    function finishCheckout(amount) {
        checkoutAmount = amount
        checkoutProvider = "yookassa"
        checkoutState = "ready"
    }

    function openCheckout() {
        openCalls++
        return browserAvailable
    }

    function clearCheckout() {
        checkoutState = "idle"
        checkoutAmount = 0
        checkoutProvider = ""
    }
}
