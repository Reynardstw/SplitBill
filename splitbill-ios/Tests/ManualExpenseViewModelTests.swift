@testable import SplitBill
import Foundation
import Testing

@MainActor
@Suite("Manual expense view model")
struct ManualExpenseViewModelTests {
    @Test("Integer preview preserves IDR and validates manual discount allocation")
    func financialPreview() {
        let participantID = UUID()
        let group = GroupDetail(
            id: UUID(),
            name: "Dinner",
            createdBy: UUID(),
            createdAt: nil,
            members: [
                .init(
                    membershipID: UUID(),
                    participantID: participantID,
                    role: .admin,
                    kind: "guest",
                    user: nil,
                    guestName: "Guest"
                )
            ]
        )
        let model = ManualExpenseViewModel(
            group: group,
            client: MockExpenseClient(),
            receiptImporter: MockReceiptImporter()
        )
        model.title = "Dinner"
        model.items = [.init(name: "Food", price: "20000")]
        model.discountMode = .manual
        model.discount = "1000"
        model.manualDiscountAmounts[participantID] = "1000"
        model.tax = "1100"
        model.service = "500"

        #expect(model.subtotal == 20_000)
        #expect(model.declaredTotal == 20_600)
        #expect(model.discountConfigurationIsValid)
        #expect(model.canSubmit)
    }

    @Test("Percentage inputs use basis points without floating-point money")
    func percentagePreview() {
        let participantID = UUID()
        let group = GroupDetail(
            id: UUID(),
            name: "Lunch",
            createdBy: UUID(),
            createdAt: nil,
            members: [
                .init(
                    membershipID: UUID(),
                    participantID: participantID,
                    role: .admin,
                    kind: "guest",
                    user: nil,
                    guestName: "Guest"
                )
            ]
        )
        let model = ManualExpenseViewModel(group: group, client: MockExpenseClient(), receiptImporter: MockReceiptImporter())
        model.title = "Lunch"
        model.items = [.init(name: "Food", price: "20000")]
        model.discountInputKind = .percentage
        model.discount = "10"
        model.taxInputKind = .percentage
        model.tax = "11"

        #expect(IDRFormatter.basisPoints(from: model.tax) == 1_100)
        #expect(model.declaredTotal == 19_980)
        #expect(model.canSubmit)
    }
}

private struct MockReceiptImporter: ReceiptImporter {
    func importReceipt(from pages: [Data]) async throws -> ReceiptDraft { throw ReceiptImportError.noText }
}

private struct MockExpenseClient: ExpenseClient {
    func create(groupID: UUID, request: CreateExpenseRequest) async throws -> ExpenseDetail { throw APIError.invalidResponse }
    func expenses(groupID: UUID) async throws -> [ExpenseSummary] { [] }
    func expense(id: UUID) async throws -> ExpenseDetail { throw APIError.invalidResponse }
    func claim(itemID: UUID, participantID: UUID) async throws -> ExpenseMutationResponse { throw APIError.invalidResponse }
    func markNoItems(expenseID: UUID) async throws -> ExpenseMutationResponse { throw APIError.invalidResponse }
    func markTransferred(settlementID: UUID, adjustment: Bool) async throws -> SettlementActionResponse { throw APIError.invalidResponse }
    func confirmReceived(settlementID: UUID, adjustment: Bool) async throws -> SettlementActionResponse { throw APIError.invalidResponse }
    func createGuestReport(expenseID: UUID, participant: ExpenseParticipant) async throws -> GuestReportLink { throw APIError.invalidResponse }
    func revokeGuestReportToken(id: UUID) async throws { throw APIError.invalidResponse }
}
