import Fluent
import Foundation
import Vapor

struct ExpenseReadService: Sendable {
    func list(
        groupID: UUID,
        actorID: UUID,
        pageRequest: PageRequest,
        on database: any Database
    ) async throws -> Page<ExpenseSummaryResponse> {
        guard let actorParticipant = try await Participant.query(on: database).filter(\.$user.$id == actorID).first(),
              try await GroupMember.query(on: database)
                .filter(\.$group.$id == groupID)
                .filter(\.$participant.$id == actorParticipant.requireID())
                .filter(\.$status == GroupMemberStatus.accepted.rawValue)
                .first() != nil
        else {
            throw APIError(status: .notFound, code: "group_not_found", message: "Grup tidak ditemukan.")
        }
        let page = try await Expense.query(on: database)
            .filter(\.$group.$id == groupID)
            .sort(\.$occurredAt, .descending)
            .paginate(pageRequest)
        return try page.map {
            .init(
                id: try $0.requireID(),
                title: $0.title,
                status: ExpenseStatus(rawValue: $0.status) ?? .pendingClaims,
                declaredTotal: $0.declaredTotal,
                occurredAt: $0.occurredAt,
                finalizedAt: $0.finalizedAt,
                financialVersion: $0.financialVersion
            )
        }
    }

    func detail(expenseID: UUID, actorID: UUID, on database: any Database) async throws -> ExpenseDetailResponse {
        guard let expense = try await Expense.find(expenseID, on: database),
              let actorParticipant = try await Participant.query(on: database).filter(\.$user.$id == actorID).first(),
              try await GroupMember.query(on: database)
                .filter(\.$group.$id == expense.$group.id)
                .filter(\.$participant.$id == actorParticipant.requireID())
                .filter(\.$status == GroupMemberStatus.accepted.rawValue)
                .first() != nil
        else {
            throw APIError(status: .notFound, code: "expense_not_found", message: "Expense tidak ditemukan.")
        }

        let participants = try await ExpenseParticipant.query(on: database)
            .filter(\.$expense.$id == expenseID)
            .sort(\.$position, .ascending)
            .all()
        let participantIDs = participants.map { $0.$participant.id }
        let participantRecords = try await Participant.query(on: database)
            .filter(\.$id ~~ participantIDs)
            .with(\.$user)
            .all()
        let participantByID = try Dictionary(uniqueKeysWithValues: participantRecords.map {
            (try $0.requireID(), $0)
        })
        let items = try await ExpenseItem.query(on: database)
            .filter(\.$expense.$id == expenseID)
            .sort(\.$position, .ascending)
            .all()
        let itemIDs = try items.map { try $0.requireID() }
        let claims = try await ItemClaim.query(on: database)
            .filter(\.$item.$id ~~ itemIDs)
            .all()
        let claimsByItem = Dictionary(grouping: claims, by: { $0.$item.id })
        let settlements = try await Settlement.query(on: database)
            .filter(\.$expense.$id == expenseID)
            .sort(\.$createdAt, .ascending)
            .all()
        let adjustments = try await SettlementAdjustment.query(on: database)
            .filter(\.$expense.$id == expenseID)
            .sort(\.$createdAt, .ascending)
            .all()

        return try .init(
            id: expense.requireID(),
            groupID: expense.$group.id,
            title: expense.title,
            paidByParticipantID: expense.$paidBy.id,
            status: ExpenseStatus(rawValue: expense.status) ?? .pendingClaims,
            declaredTotal: expense.declaredTotal,
            discountAmount: expense.discountAmount,
            taxAmount: expense.taxAmount,
            serviceAmount: expense.serviceAmount,
            claimTimeoutAt: expense.claimTimeoutAt,
            finalizedAt: expense.finalizedAt,
            financialVersion: expense.financialVersion,
            participants: try participants.map {
                guard let participant = participantByID[$0.$participant.id] else {
                    throw APIError(status: .internalServerError, code: "participant_missing", message: "Data participant tidak konsisten.")
                }
                let user = participant.$user.value ?? nil
                return .init(
                    participantID: $0.$participant.id,
                    userID: participant.$user.id,
                    displayName: user?.displayName ?? participant.guestName ?? "Guest",
                    kind: participant.$user.id == nil ? "guest" : "user",
                    position: $0.position,
                    hasActed: $0.hasActed,
                    rejectedAt: $0.rejectedAt
                )
            },
            items: try items.map { item in
                let itemID = try item.requireID()
                return .init(
                    id: itemID,
                    name: item.name,
                    quantity: item.quantity,
                    totalPrice: item.totalPrice,
                    position: item.position,
                    claimantIDs: claimsByItem[itemID, default: []].map { $0.$participant.id }
                )
            },
            settlements: try settlements.map {
                .init(
                    id: try $0.requireID(),
                    fromParticipantID: $0.$fromParticipant.id,
                    toParticipantID: $0.$toParticipant.id,
                    amount: $0.amount,
                    status: SettlementStatus(rawValue: $0.status) ?? .pending,
                    financialVersion: $0.financialVersion
                )
            },
            adjustments: try adjustments.map {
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
