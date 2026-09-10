import Fluent
import Foundation
import SQLKit
import Vapor

struct SettlementAdjustmentService: Sendable {
    func markTransferred(adjustmentID: UUID, actorID: UUID, on database: any Database) async throws -> SettlementAdjustment {
        try await mutate(adjustmentID: adjustmentID, actorID: actorID, isConfirmation: false, on: database)
    }

    func confirmReceived(adjustmentID: UUID, actorID: UUID, on database: any Database) async throws -> SettlementAdjustment {
        try await mutate(adjustmentID: adjustmentID, actorID: actorID, isConfirmation: true, on: database)
    }

    private func mutate(
        adjustmentID: UUID,
        actorID: UUID,
        isConfirmation: Bool,
        on database: any Database
    ) async throws -> SettlementAdjustment {
        try await database.transaction { transaction in
            guard let sql = transaction as? any SQLDatabase else {
                throw APIError(status: .internalServerError, code: "database_capability_missing", message: "Database tidak mendukung adjustment lock.")
            }
            try await sql.raw("SELECT pg_advisory_xact_lock(hashtextextended(\(bind: adjustmentID.uuidString), 3))").run()
            let adjustment = try await SettlementAdjustment.query(on: transaction)
                .filter(\.$id == adjustmentID)
                .with(\.$expense)
                .with(\.$fromParticipant) { participant in participant.with(\.$user) }
                .with(\.$toParticipant) { participant in participant.with(\.$user) }
                .first()
            guard let adjustment,
                  let actorParticipant = try await Participant.query(on: transaction).filter(\.$user.$id == actorID).first(),
                  try await GroupMember.query(on: transaction)
                    .filter(\.$group.$id == adjustment.expense.$group.id)
                    .filter(\.$participant.$id == actorParticipant.requireID())
                    .filter(\.$status == GroupMemberStatus.accepted.rawValue)
                    .first() != nil
            else {
                throw APIError.unauthorized
            }

            let current = SettlementStatus(rawValue: adjustment.status) ?? .pending
            if isConfirmation {
                if current == .confirmed { return adjustment }
                guard current == .awaitingConfirmation else {
                    throw APIError(status: .conflict, code: "transfer_required", message: "Transfer adjustment harus ditandai terlebih dahulu.")
                }
                guard adjustment.toParticipant.$user.id == actorID || adjustment.toParticipant.user == nil else {
                    throw APIError(status: .forbidden, code: "adjustment_receiver_required", message: "Hanya penerima yang dapat mengonfirmasi adjustment.")
                }
                adjustment.status = SettlementStatus.confirmed.rawValue
                adjustment.$confirmedBy.id = actorID
                adjustment.confirmedAt = Date()
            } else {
                if current == .awaitingConfirmation || current == .confirmed { return adjustment }
                guard adjustment.fromParticipant.$user.id == actorID || adjustment.fromParticipant.user == nil else {
                    throw APIError(status: .forbidden, code: "adjustment_payer_required", message: "Hanya pembayar yang dapat menandai adjustment.")
                }
                adjustment.status = SettlementStatus.awaitingConfirmation.rawValue
                adjustment.$transferredBy.id = actorID
                adjustment.transferredAt = Date()
            }
            try await adjustment.update(on: transaction)

            let audit = ExpenseEditLog()
            audit.$expense.id = adjustment.$expense.id
            audit.$actor.id = actorID
            audit.actorKind = "user"
            audit.field = "adjustment.\(adjustmentID.uuidString).status"
            audit.oldValue = current.rawValue
            audit.newValue = adjustment.status
            audit.financialVersion = adjustment.financialVersion
            try await audit.save(on: transaction)
            return adjustment
        }
    }
}
