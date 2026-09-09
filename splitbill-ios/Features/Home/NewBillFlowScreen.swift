import SwiftUI

struct NewBillFlowScreen: View {
    @State private var adHocPicker: AdHocParticipantPickerViewModel

    private let groupClient: any GroupClient
    private let expenseClient: any ExpenseClient
    private let receiptImporter: any ReceiptImporter
    let onCreated: @MainActor (ExpenseDetail) -> Void

    init(
        groupClient: any GroupClient,
        friendshipClient: any FriendshipClient,
        expenseClient: any ExpenseClient,
        receiptImporter: any ReceiptImporter,
        onCreated: @escaping @MainActor (ExpenseDetail) -> Void
    ) {
        _adHocPicker = State(initialValue: .init(groupClient: groupClient, friendshipClient: friendshipClient))
        self.groupClient = groupClient
        self.expenseClient = expenseClient
        self.receiptImporter = receiptImporter
        self.onCreated = onCreated
    }

    var body: some View {
        ManualExpenseScreen(
            client: expenseClient,
            receiptImporter: receiptImporter,
            groupClient: groupClient,
            adHocPicker: adHocPicker,
            onCreated: onCreated
        )
    }
}
