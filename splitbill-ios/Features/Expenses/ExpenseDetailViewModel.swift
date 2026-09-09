import Foundation
import Observation

@MainActor
@Observable
final class ExpenseDetailViewModel {
    private(set) var expense: ExpenseDetail?
    private(set) var isLoading = false
    private(set) var isMutating = false
    private(set) var errorMessage: String?
    var guestReportLink: GuestReportLink?

    private let expenseID: UUID
    private let client: any ExpenseClient

    init(expenseID: UUID, client: any ExpenseClient) {
        self.expenseID = expenseID
        self.client = client
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            expense = try await client.expense(id: expenseID)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func claim(itemID: UUID, participantID: UUID) async {
        await mutate {
            _ = try await client.claim(itemID: itemID, participantID: participantID)
        }
    }

    func respondToAssignment(participantID: UUID, decision: AssignmentDecision) async {
        await mutate {
            _ = try await client.respond(expenseID: expenseID, participantID: participantID, decision: decision)
        }
    }

    func markNoItems() async {
        await mutate {
            _ = try await client.markNoItems(expenseID: expenseID)
        }
    }

    func markTransferred(_ settlement: Settlement, adjustment: Bool) async {
        await mutate {
            _ = try await client.markTransferred(settlementID: settlement.id, adjustment: adjustment)
        }
    }

    func confirmReceived(_ settlement: Settlement, adjustment: Bool) async {
        await mutate {
            _ = try await client.confirmReceived(settlementID: settlement.id, adjustment: adjustment)
        }
    }

    func createGuestReport(for participant: ExpenseParticipant) async {
        isMutating = true
        errorMessage = nil
        defer { isMutating = false }
        do {
            guestReportLink = try await client.createGuestReport(expenseID: expenseID, participant: participant)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func revokeGuestReport() async {
        guard let link = guestReportLink else { return }
        isMutating = true
        errorMessage = nil
        defer { isMutating = false }
        do {
            try await client.revokeGuestReportToken(id: link.id)
            guestReportLink = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func mutate(_ operation: () async throws -> Void) async {
        isMutating = true
        errorMessage = nil
        defer { isMutating = false }
        do {
            try await operation()
            expense = try await client.expense(id: expenseID)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
