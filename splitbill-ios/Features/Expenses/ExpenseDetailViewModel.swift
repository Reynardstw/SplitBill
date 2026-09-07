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

    /// Satu keputusan Accept/Reject untuk SELURUH assignment yang sudah
    /// dibuat pembuat expense ke `participantID` sekaligus -- dipakai
    /// banner ringkasan "Kamu di-assign untuk: ..." di layar detail.
    /// Bukan lagi loop `claim()` per item: satu panggilan ke endpoint
    /// `respond` yang menandai `hasActed`/`rejectedAt` participant ini
    /// langsung untuk seluruh expense. Reject TIDAK menghapus assignment
    /// yang sudah ada -- pembuat expense yang lihat badge merah dan
    /// re-assign manual (lihat `ItemClaimService.respond` di backend).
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
