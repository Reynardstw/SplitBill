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

            let targetExists = try await ExpenseParticipant.query(on: transaction)
                .filter(\.$expense.$id == expenseID)
                .filter(\.$participant.$id == participantID)
                .first() != nil
            guard let actorParticipant = try await Participant.query(on: transaction)
                .filter(\.$user.$id == actorID)
                .first(),
                  let actorExpenseParticipant = try await ExpenseParticipant.query(on: transaction)
                .filter(\.$expense.$id == expenseID)
                .filter(\.$participant.$id == actorParticipant.requireID())
                .first(),
                  targetExists
            else {
                throw APIError(status: .forbidden, code: "expense_participant_required", message: "Participant tidak termasuk dalam expense.")
            }

            let isSelfClaim = participantID == (try actorParticipant.requireID())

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

                }
            }
            actorExpenseParticipant.hasActed = true
            actorExpenseParticipant.actedAt = Date()
            try await actorExpenseParticipant.update(on: transaction)
            return expenseID
        }
        return try await finalization.attempt(expenseID: expenseID, actorID: actorID, on: database)
    }

    func respond(
        expenseID: UUID,
        participantID: UUID,
        decision: AssignmentDecision,
        actorID: UUID,
        on database: any Database
    ) async throws -> Expense {
        try await database.transaction { transaction in
            guard let actorParticipant = try await Participant.query(on: transaction)
                .filter(\.$user.$id == actorID)
                .first(),
                  try actorParticipant.requireID() == participantID
            else {
                throw APIError(status: .forbidden, code: "expense_participant_required", message: "Hanya participant yang bersangkutan yang bisa merespons assignment ini.")
            }
            guard let row = try await ExpenseParticipant.query(on: transaction)
                .filter(\.$expense.$id == expenseID)
                .filter(\.$participant.$id == participantID)
                .first()
            else {
                throw APIError(status: .forbidden, code: "expense_participant_required", message: "Participant tidak termasuk dalam expense.")
            }
            switch decision {
            case .accept:
                row.hasActed = true
                row.actedAt = Date()
                row.rejectedAt = nil
            case .reject:
                row.rejectedAt = Date()
            }
            try await row.update(on: transaction)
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
