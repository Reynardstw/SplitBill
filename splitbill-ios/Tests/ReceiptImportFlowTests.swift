@testable import SplitBill
import Foundation
import Testing

@MainActor
@Suite("Receipt import flow")
struct ReceiptImportFlowTests {
    @Test("Expense is not sent before OCR review confirmation")
    func confirmationGate() async {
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
                    status: .accepted,
                    kind: "guest",
                    user: nil,
                    guestName: "Guest"
                )
            ]
        )
        let client = ExpenseClientSpy()
        let importer = StubReceiptImporter(
            draft: .init(
                merchantName: "Warung",
                items: [
                    .init(
                        name: "Mie",
                        quantity: 1,
                        totalPrice: 20_000,
                        sourceLineID: UUID(),
                        hasLowConfidence: false
                    )
                ],
                subtotal: 20_000,
                discount: 0,
                tax: 0,
                service: 0,
                total: 20_000,
                reviewLines: []
            )
        )
        let model = ManualExpenseViewModel(group: group, client: client, receiptImporter: importer)

        await model.importReceipt(pages: [Data([1, 2, 3])])
        #expect(model.receiptNeedsConfirmation)
        // Judul tidak boleh diisi dari nama merchant hasil OCR -- penamaan bill
        // sepenuhnya milik pengguna.
        #expect(model.title.isEmpty, "hasil scan tidak boleh menamai bill sendiri")
        #expect(!model.canSubmit)
        #expect(await model.create() == nil)
        #expect(await client.numberOfCreates() == 0)

        for index in model.items.indices {
            model.items[index].assignedParticipantIDs = [participantID]
        }

        model.title = "Warung"
        model.confirmReceiptReview()
        #expect(model.canSubmit)
    }
}

private struct StubReceiptImporter: ReceiptImporter {
    let draft: ReceiptDraft
    func importReceipt(from pages: [Data]) async throws -> ReceiptDraft { draft }
}

private actor ExpenseClientSpy: ExpenseClient {
    private var createCount = 0

    func numberOfCreates() -> Int { createCount }

    func create(groupID: UUID?, request: CreateExpenseRequest) async throws -> ExpenseDetail {
        createCount += 1
        throw APIError.invalidResponse
    }

    func resolveParticipants(friendEmails: [String]) async throws -> [ResolvedParticipant] { [] }

    func expenses(groupID: UUID) async throws -> [ExpenseSummary] { [] }
    func expense(id: UUID) async throws -> ExpenseDetail { throw APIError.invalidResponse }
    func claim(itemID: UUID, participantID: UUID) async throws -> ExpenseMutationResponse { throw APIError.invalidResponse }
    func markNoItems(expenseID: UUID) async throws -> ExpenseMutationResponse { throw APIError.invalidResponse }
    func respond(expenseID: UUID, participantID: UUID, decision: AssignmentDecision) async throws -> ExpenseMutationResponse { throw APIError.invalidResponse }
    func markTransferred(settlementID: UUID, adjustment: Bool) async throws -> SettlementActionResponse { throw APIError.invalidResponse }
    func confirmReceived(settlementID: UUID, adjustment: Bool) async throws -> SettlementActionResponse { throw APIError.invalidResponse }
    func createGuestReport(expenseID: UUID, participant: ExpenseParticipant) async throws -> GuestReportLink { throw APIError.invalidResponse }
    func revokeGuestReportToken(id: UUID) async throws { throw APIError.invalidResponse }
}
