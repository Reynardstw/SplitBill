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
                    status: .accepted,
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
        model.items = [.init(name: "Food", price: "20000", assignedParticipantIDs: [participantID])]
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
                    status: .accepted,
                    kind: "guest",
                    user: nil,
                    guestName: "Guest"
                )
            ]
        )
        let model = ManualExpenseViewModel(group: group, client: MockExpenseClient(), receiptImporter: MockReceiptImporter())
        model.title = "Lunch"
        model.items = [.init(name: "Food", price: "20000", assignedParticipantIDs: [participantID])]
        model.discountInputKind = .percentage
        model.discount = "10"
        model.taxInputKind = .percentage
        model.tax = "11"

        #expect(IDRFormatter.basisPoints(from: model.tax) == 1_100)
        #expect(model.declaredTotal == 19_980)
        #expect(model.canSubmit)
    }

    @Test("canSubmit is false when a group exists and an item has no assignment")
    func canSubmitFalseWhenItemUnassigned() {
        let alice = UUID()
        let bob = UUID()
        let group = makeGroup(participantIDs: [alice, bob])
        let model = ManualExpenseViewModel(group: group, client: MockExpenseClient(), receiptImporter: MockReceiptImporter())
        model.title = "Dinner"
        model.payerID = alice
        model.selectedParticipantIDs = [alice, bob]
        model.items = [
            .init(name: "Food A", price: "10000", assignedParticipantIDs: [alice]),
            .init(name: "Food B", price: "10000", assignedParticipantIDs: [])
        ]

        #expect(!model.canSubmit, "an item with no assignment must block submission when the group already exists")
    }

    @Test("canSubmit is true when a group exists and every item has at least one assignment")
    func canSubmitTrueWhenAllItemsAssigned() {
        let alice = UUID()
        let bob = UUID()
        let group = makeGroup(participantIDs: [alice, bob])
        let model = ManualExpenseViewModel(group: group, client: MockExpenseClient(), receiptImporter: MockReceiptImporter())
        model.title = "Dinner"
        model.payerID = alice
        model.selectedParticipantIDs = [alice, bob]
        model.items = [
            .init(name: "Food A", price: "10000", assignedParticipantIDs: [alice]),
            .init(name: "Food B", price: "10000", assignedParticipantIDs: [alice, bob])
        ]

        #expect(model.canSubmit)
    }

    @Test("create() submits one claim per assignment, matched to the right item by position")
    func createSubmitsClaimsMatchedByPosition() async {
        let alice = UUID()
        let bob = UUID()
        let group = makeGroup(participantIDs: [alice, bob])
        let itemAID = UUID()
        let itemBID = UUID()
        let client = RecordingExpenseClient(itemIDsByPosition: [0: itemAID, 1: itemBID])
        let model = ManualExpenseViewModel(group: group, client: client, receiptImporter: MockReceiptImporter())
        model.title = "Dinner"
        model.payerID = alice
        model.selectedParticipantIDs = [alice, bob]
        model.items = [
            .init(name: "Food A", price: "10000", assignedParticipantIDs: [alice]),
            .init(name: "Food B", price: "10000", assignedParticipantIDs: [alice, bob])
        ]

        let created = await model.create()
        let calls = await client.claimCalls
        let refetched = await client.expenseRefetched

        #expect(created != nil)
        #expect(calls.count == 3, "one claim call per (item, assigned participant) pair")
        #expect(Set(calls.filter { $0.itemID == itemAID }.map(\.participantID)) == [alice], "item A must only be claimed for alice")
        #expect(Set(calls.filter { $0.itemID == itemBID }.map(\.participantID)) == [alice, bob], "item B must be claimed for both alice and bob")
        #expect(refetched, "expense should be re-fetched after claims so claimantIDs reflect the new state")
    }

    @Test("create() refuses to submit (and calls no client method at all) when an existing group has an unassigned item")
    func createRefusesWhenGroupExistsAndItemUnassigned() async {
        let alice = UUID()
        let group = makeGroup(participantIDs: [alice])
        let client = RecordingExpenseClient(itemIDsByPosition: [0: UUID()])
        let model = ManualExpenseViewModel(group: group, client: client, receiptImporter: MockReceiptImporter())
        model.title = "Solo lunch"
        model.payerID = alice
        model.selectedParticipantIDs = [alice]
        model.items = [.init(name: "Food", price: "10000")]

        let created = await model.create()
        let calls = await client.claimCalls
        let refetched = await client.expenseRefetched

        #expect(created == nil, "create() must bail out via the canSubmit guard, not attempt the request")
        #expect(calls.isEmpty, "no expense was created, so no claim call should happen either")
        #expect(!refetched)
    }


    @Test("Bill lepas tidak menempel grup dan butuh minimal dua peserta")
    func standaloneBillRules() {
        let aliceID = UUID()
        let bobID = UUID()
        func participant(_ id: UUID, _ name: String) -> GroupParticipant {
            .init(
                membershipID: nil,
                participantID: id,
                role: .member,
                status: .accepted,
                kind: "guest",
                user: nil,
                guestName: name
            )
        }

        let solo = ManualExpenseViewModel(
            participants: [participant(aliceID, "Alice")],
            pendingGuests: [],
            client: MockExpenseClient(),
            receiptImporter: MockReceiptImporter()
        )
        solo.title = "Sendirian"
        solo.items = [.init(name: "Kopi", price: "10000", assignedParticipantIDs: [aliceID])]

        #expect(solo.groupID == nil, "bill lepas tidak boleh menempel pada grup")
        #expect(!solo.canSubmit, "satu peserta tidak cukup untuk bill lepas")

        let shared = ManualExpenseViewModel(
            participants: [participant(aliceID, "Alice"), participant(bobID, "Bob")],
            pendingGuests: [.init(id: bobID, name: "Bob")],
            client: MockExpenseClient(),
            receiptImporter: MockReceiptImporter()
        )
        shared.title = "Berdua"
        shared.items = [.init(name: "Nasi", price: "30000", assignedParticipantIDs: [aliceID, bobID])]

        #expect(shared.groupID == nil)
        #expect(shared.selectedParticipantIDs == [aliceID, bobID], "semua peserta ikut terpilih secara bawaan")
        #expect(shared.pendingGuests.count == 1, "tamu yang belum ada di server ikut dibawa ke request create")
        #expect(shared.canSubmit)
    }
}

private func makeGroup(participantIDs: [UUID]) -> GroupDetail {
    GroupDetail(
        id: UUID(),
        name: "Test Group",
        createdBy: participantIDs[0],
        createdAt: nil,
        members: participantIDs.enumerated().map { index, id in
            .init(
                membershipID: UUID(),
                participantID: id,
                role: index == 0 ? .admin : .member,
                status: .accepted,
                kind: "user",
                user: .init(id: id, email: "p\(index)@test.local", displayName: "Participant \(index)", createdAt: nil),
                guestName: nil
            )
        }
    )
}

private func makeExpenseDetail(groupID: UUID?, itemIDsByPosition: [Int: UUID], claimantsByItem: [UUID: [UUID]] = [:]) -> ExpenseDetail {
    let items = itemIDsByPosition.sorted { $0.key < $1.key }.map { position, itemID in
        ExpenseItem(
            id: itemID,
            name: "Item \(position)",
            quantity: 1,
            totalPrice: 10_000,
            position: position,
            claimantIDs: claimantsByItem[itemID] ?? []
        )
    }
    return ExpenseDetail(
        id: UUID(),
        groupID: groupID,
        title: "Test Expense",
        paidByParticipantID: UUID(),
        status: .pendingClaims,
        declaredTotal: 10_000 * Int64(items.count),
        discountAmount: 0,
        taxAmount: 0,
        serviceAmount: 0,
        claimTimeoutAt: Date().addingTimeInterval(3600),
        finalizedAt: nil,
        financialVersion: 1,
        participants: [],
        items: items,
        settlements: [],
        adjustments: []
    )
}

private struct RecordingExpenseClient: ExpenseClient {
    let itemIDsByPosition: [Int: UUID]
    let recorder = ClaimCallRecorder()

    func create(groupID: UUID?, request: CreateExpenseRequest) async throws -> ExpenseDetail {
        makeExpenseDetail(groupID: groupID, itemIDsByPosition: itemIDsByPosition)
    }
    func resolveParticipants(friendEmails: [String]) async throws -> [ResolvedParticipant] { [] }
    func expenses(groupID: UUID) async throws -> [ExpenseSummary] { [] }
    func expense(id: UUID) async throws -> ExpenseDetail {
        await recorder.markRefetched()
        return makeExpenseDetail(
            groupID: UUID(),
            itemIDsByPosition: itemIDsByPosition,
            claimantsByItem: await recorder.claimantsByItem()
        )
    }
    func claim(itemID: UUID, participantID: UUID) async throws -> ExpenseMutationResponse {
        await recorder.record(itemID: itemID, participantID: participantID)
        return ExpenseMutationResponse(expenseID: UUID(), status: .pendingClaims, finalizedAt: nil)
    }
    func markNoItems(expenseID: UUID) async throws -> ExpenseMutationResponse { throw APIError.invalidResponse }
    func respond(expenseID: UUID, participantID: UUID, decision: AssignmentDecision) async throws -> ExpenseMutationResponse { throw APIError.invalidResponse }
    func markTransferred(settlementID: UUID, adjustment: Bool) async throws -> SettlementActionResponse { throw APIError.invalidResponse }
    func confirmReceived(settlementID: UUID, adjustment: Bool) async throws -> SettlementActionResponse { throw APIError.invalidResponse }
    func createGuestReport(expenseID: UUID, participant: ExpenseParticipant) async throws -> GuestReportLink { throw APIError.invalidResponse }
    func revokeGuestReportToken(id: UUID) async throws { throw APIError.invalidResponse }

    var claimCalls: [(itemID: UUID, participantID: UUID)] {
        get async { await recorder.all() }
    }
    var expenseRefetched: Bool {
        get async { await recorder.wasRefetched() }
    }
}

private actor ClaimCallRecorder {
    private var calls: [(itemID: UUID, participantID: UUID)] = []
    private var refetched = false

    func record(itemID: UUID, participantID: UUID) {
        calls.append((itemID, participantID))
    }

    func markRefetched() {
        refetched = true
    }

    func wasRefetched() -> Bool { refetched }

    func all() -> [(itemID: UUID, participantID: UUID)] { calls }

    func claimantsByItem() -> [UUID: [UUID]] {
        Dictionary(grouping: calls, by: \.itemID).mapValues { $0.map(\.participantID) }
    }
}

private struct MockReceiptImporter: ReceiptImporter {
    func importReceipt(from pages: [Data]) async throws -> ReceiptDraft { throw ReceiptImportError.noText }
}

private struct MockExpenseClient: ExpenseClient {
    func create(groupID: UUID?, request: CreateExpenseRequest) async throws -> ExpenseDetail { throw APIError.invalidResponse }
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
