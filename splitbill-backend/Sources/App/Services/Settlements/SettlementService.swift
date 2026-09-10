import Fluent
import Foundation
import SQLKit
import Vapor

struct SettlementService: Sendable {
    func markTransferred(settlementID: UUID, actorID: UUID, on database: any Database) async throws -> Settlement {
        try await mutate(settlementID: settlementID, actorID: actorID, action: .transfer, on: database)
    }

    func confirmReceived(settlementID: UUID, actorID: UUID, on database: any Database) async throws -> Settlement {
        try await mutate(settlementID: settlementID, actorID: actorID, action: .confirm, on: database)
    }

    private enum Action: Sendable {
        case transfer
        case confirm
    }

    private func mutate(
        settlementID: UUID,
        actorID: UUID,
        action: Action,
        on database: any Database
    ) async throws -> Settlement {
        try await database.transaction { transaction in
            guard let sql = transaction as? any SQLDatabase else {
                throw APIError(status: .internalServerError, code: "database_capability_missing", message: "Database tidak mendukung settlement lock.")
            }
            try await sql.raw("SELECT pg_advisory_xact_lock(hashtextextended(\(bind: settlementID.uuidString), 2))").run()

            let settlement = try await Settlement.query(on: transaction)
                .filter(\.$id == settlementID)
                .with(\.$expense)
                .with(\.$fromParticipant) { participant in participant.with(\.$user) }
                .with(\.$toParticipant) { participant in participant.with(\.$user) }
                .first()
            guard let settlement else {
                throw APIError(status: .notFound, code: "settlement_not_found", message: "Settlement tidak ditemukan.")
            }
            guard let actorParticipant = try await Participant.query(on: transaction)
                .filter(\.$user.$id == actorID)
                .first(),
                  try await GroupMember.query(on: transaction)
                .filter(\.$group.$id == settlement.expense.$group.id)
                .filter(\.$participant.$id == actorParticipant.requireID())
                .filter(\.$status == GroupMemberStatus.accepted.rawValue)
                .first() != nil
            else {
                throw APIError.unauthorized
            }

            let current = SettlementStatus(rawValue: settlement.status) ?? .pending
            switch action {
            case .transfer:
                if current == .awaitingConfirmation || current == .confirmed { return settlement }
                let payerIsActor = settlement.fromParticipant.$user.id == actorID
                let payerIsGuest = settlement.fromParticipant.user == nil
                guard payerIsActor || payerIsGuest else {
                    throw APIError(status: .forbidden, code: "settlement_payer_required", message: "Hanya pembayar yang dapat menandai transfer.")
                }
                settlement.status = SettlementStatus.awaitingConfirmation.rawValue
                settlement.$transferredBy.id = actorID
                settlement.transferredAt = Date()
            case .confirm:
                if current == .confirmed { return settlement }
                guard current == .awaitingConfirmation else {
                    throw APIError(status: .conflict, code: "transfer_required", message: "Transfer harus ditandai terlebih dahulu.")
                }
                let receiverIsActor = settlement.toParticipant.$user.id == actorID
                let receiverIsGuest = settlement.toParticipant.user == nil
                guard receiverIsActor || receiverIsGuest else {
                    throw APIError(status: .forbidden, code: "settlement_receiver_required", message: "Hanya penerima yang dapat mengonfirmasi.")
                }
                settlement.status = SettlementStatus.confirmed.rawValue
                settlement.$confirmedBy.id = actorID
                settlement.confirmedAt = Date()
            }
            try await settlement.update(on: transaction)

            let audit = ExpenseEditLog()
            audit.$expense.id = settlement.$expense.id
            audit.$actor.id = actorID
            audit.actorKind = "user"
            audit.field = "settlement.\(settlementID.uuidString).status"
            audit.oldValue = current.rawValue
            audit.newValue = settlement.status
            audit.financialVersion = settlement.financialVersion
            try await audit.save(on: transaction)
            return settlement
        }
    }
}
