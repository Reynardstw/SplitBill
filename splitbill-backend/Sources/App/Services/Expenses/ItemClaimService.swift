import Fluent
import Foundation
import Vapor

struct ItemClaimService: Sendable {
    private let finalization = ExpenseFinalizationService()

    func claim(
        itemID: UUID,
        participantID: UUID,
        actorID: UUID,
        on database: any Database
    ) async throws -> Expense {
        let expenseID = try await database.transaction { transaction -> UUID in
            guard let item = try await ExpenseItem.find(itemID, on: transaction),
                  let expense = try await Expense.find(item.$expense.id, on: transaction),
                  ExpenseStatus(rawValue: expense.status) == .pendingClaims
            else {
                throw APIError(status: .conflict, code: "expense_not_claimable", message: "Expense tidak dapat diklaim.")
            }
            let expenseID = try expense.requireID()
            let target = try await ExpenseParticipant.query(on: transaction)
                .filter(\.$expense.$id == expenseID)
                .filter(\.$participant.$id == participantID)
                .with(\.$participant) { participant in participant.with(\.$user) }
                .first()
            guard let actorParticipant = try await Participant.query(on: transaction)
                .filter(\.$user.$id == actorID)
                .first(),
                  let actorExpenseParticipant = try await ExpenseParticipant.query(on: transaction)
                .filter(\.$expense.$id == expenseID)
                .filter(\.$participant.$id == actorParticipant.requireID())
                .first(),
                  let target
            else {
                throw APIError(status: .forbidden, code: "expense_participant_required", message: "Participant tidak termasuk dalam expense.")
            }

            let isSelfClaim = participantID == (try actorParticipant.requireID())
            guard isSelfClaim || target.participant.user == nil else {
                throw APIError(status: .forbidden, code: "cannot_assign_account", message: "Participant berakun harus melakukan self-claim.")
            }

            if try await ItemClaim.query(on: transaction)
                .filter(\.$item.$id == itemID)
                .filter(\.$participant.$id == participantID)
                .first() == nil
            {
                do {
                    try await ItemClaim(
                        itemID: itemID,
                        participantID: participantID,
                        assignedBy: isSelfClaim ? nil : actorID
                    ).save(on: transaction)
                } catch let error as any DatabaseError where error.isConstraintFailure {
                    // A retry racing the original claim is idempotent.
                }
            }
            actorExpenseParticipant.hasActed = true
            actorExpenseParticipant.actedAt = Date()
            try await actorExpenseParticipant.update(on: transaction)
            return expenseID
        }
        return try await finalization.attempt(expenseID: expenseID, actorID: actorID, on: database)
    }

    func markNoItems(expenseID: UUID, actorID: UUID, on database: any Database) async throws -> Expense {
        try await database.transaction { transaction in
            guard let actorParticipant = try await Participant.query(on: transaction)
                .filter(\.$user.$id == actorID)
                .first(),
                  let row = try await ExpenseParticipant.query(on: transaction)
                .filter(\.$expense.$id == expenseID)
                .filter(\.$participant.$id == actorParticipant.requireID())
                .first()
            else {
                throw APIError(status: .forbidden, code: "expense_participant_required", message: "Participant tidak termasuk dalam expense.")
            }
            row.hasActed = true
            row.actedAt = Date()
            try await row.update(on: transaction)
        }
        return try await finalization.attempt(expenseID: expenseID, actorID: actorID, on: database)
    }
}
