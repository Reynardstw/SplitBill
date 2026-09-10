import Fluent
import Foundation
import Vapor

struct GuestReportService: Sendable {
    func createToken(
        expenseID: UUID,
        participantID: UUID,
        expiresInDays: Int?,
        actorID: UUID,
        on database: any Database
    ) async throws -> (GuestReportToken, String) {
        // Yang berhak membagikan tautan guest adalah pembuat bill itu sendiri.
        // Sebelumnya dipakai pembuat grup, yang jadi tidak berlaku untuk bill lepas.
        guard let expense = try await Expense.find(expenseID, on: database),
              expense.$creator.id == actorID,
              let participant = try await Participant.find(participantID, on: database),
              participant.guestName != nil,
              try await ExpenseParticipant.query(on: database)
                .filter(\.$expense.$id == expenseID)
                .filter(\.$participant.$id == participantID)
                .first() != nil
        else {
            throw APIError(status: .forbidden, code: "guest_report_not_allowed", message: "Guest report cannot be created.")
        }

        let days = expiresInDays ?? 30
        guard (1...90).contains(days) else {
            throw APIError(status: .badRequest, code: "invalid_expiry", message: "Token validity must be 1–90 days.")
        }
        let opaqueToken = TokenHasher.makeOpaqueToken()
        let model = GuestReportToken()
        model.$expense.id = expenseID
        model.$participant.id = participantID
        model.tokenHash = TokenHasher.hash(opaqueToken)
        model.expiresAt = Date().addingTimeInterval(TimeInterval(days * 86_400))
        model.$creator.id = actorID
        try await model.save(on: database)
        return (model, opaqueToken)
    }

    func revoke(tokenID: UUID, actorID: UUID, on database: any Database) async throws {
        let token = try await GuestReportToken.query(on: database)
            .filter(\.$id == tokenID)
            .with(\.$expense)
            .first()
        guard let token, token.expense.$creator.id == actorID else {
            throw APIError(status: .notFound, code: "guest_report_token_not_found", message: "Token not found.")
        }
        token.revokedAt = Date()
        try await token.update(on: database)
    }

    func report(opaqueToken: String, now: Date = .init(), on database: any Database) async throws -> GuestReportResponse {
        guard let token = try await GuestReportToken.query(on: database)
            .filter(\.$tokenHash == TokenHasher.hash(opaqueToken))
            .with(\.$expense)
            .with(\.$participant)
            .first(),
              token.revokedAt == nil,
              token.expiresAt > now,
              let guestName = token.participant.guestName
        else {
            throw APIError(status: .notFound, code: "guest_report_not_found", message: "Guest report is not available.")
        }
        let participantID = token.$participant.id
        let settlements = try await Settlement.query(on: database)
            .filter(\.$expense.$id == token.$expense.id)
            .group(.or) {
                $0.filter(\.$fromParticipant.$id == participantID)
                $0.filter(\.$toParticipant.$id == participantID)
            }
            .sort(\.$createdAt, .ascending)
            .all()
        let adjustments = try await SettlementAdjustment.query(on: database)
            .filter(\.$expense.$id == token.$expense.id)
            .group(.or) {
                $0.filter(\.$fromParticipant.$id == participantID)
                $0.filter(\.$toParticipant.$id == participantID)
            }
            .sort(\.$createdAt, .ascending)
            .all()
        let outgoing = try MoneyAllocator.checkedSum(
            settlements.filter { $0.$fromParticipant.id == participantID }.map(\.amount) +
            adjustments.filter { $0.$fromParticipant.id == participantID }.map(\.amount)
        )
        let incoming = try MoneyAllocator.checkedSum(
            settlements.filter { $0.$toParticipant.id == participantID }.map(\.amount) +
            adjustments.filter { $0.$toParticipant.id == participantID }.map(\.amount)
        )
        return try .init(
            expenseID: token.expense.requireID(),
            title: token.expense.title,
            status: ExpenseStatus(rawValue: token.expense.status) ?? .pendingClaims,
            declaredTotal: token.expense.declaredTotal,
            guestParticipantID: participantID,
            guestName: guestName,
            outgoingAmount: outgoing,
            incomingAmount: incoming,
            settlements: settlements.map {
                .init(
                    id: try $0.requireID(),
                    fromParticipantID: $0.$fromParticipant.id,
                    toParticipantID: $0.$toParticipant.id,
                    amount: $0.amount,
                    status: SettlementStatus(rawValue: $0.status) ?? .pending,
                    financialVersion: $0.financialVersion
                )
            },
            adjustments: adjustments.map {
                .init(
                    id: try $0.requireID(),
                    fromParticipantID: $0.$fromParticipant.id,
                    toParticipantID: $0.$toParticipant.id,
                    amount: $0.amount,
                    status: SettlementStatus(rawValue: $0.status) ?? .pending,
                    financialVersion: $0.financialVersion
                )
            }
        )
    }
}
