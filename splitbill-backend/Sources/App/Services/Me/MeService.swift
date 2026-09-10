import Fluent
import Foundation
import Vapor

struct MeService: Sendable {

    private let recentBillsLimit = 100

    func recentBills(actorID: UUID, on database: any Database) async throws -> RecentBillsResponse {
        guard let myParticipant = try await Participant.query(on: database)
            .filter(\.$user.$id == actorID)
            .first()
        else {
            return .init(youAreOwedTotal: 0, youOweTotal: 0, bills: [])
        }
        let myParticipantID = try myParticipant.requireID()

        // Feed menggabungkan dua sumber sejak grup menjadi opsional:
        // bill dari grup yang saya ikuti, dan bill lepas yang saya ikut patungan
        // di dalamnya.
        let groupIDs: [UUID?] = try await GroupMember.query(on: database)
            .filter(\.$participant.$id == myParticipantID)
            .filter(\.$status == GroupMemberStatus.accepted.rawValue)
            .all()
            .map { $0.$group.id }

        let joinedExpenseIDs = try await ExpenseParticipant.query(on: database)
            .filter(\.$participant.$id == myParticipantID)
            .all()
            .map { $0.$expense.id }

        guard !groupIDs.isEmpty || !joinedExpenseIDs.isEmpty else {
            return .init(youAreOwedTotal: 0, youOweTotal: 0, bills: [])
        }

        let expenses = try await Expense.query(on: database)
            .group(.or) { or in
                if !groupIDs.isEmpty {
                    or.filter(\.$group.$id ~~ groupIDs)
                }
                if !joinedExpenseIDs.isEmpty {
                    or.filter(\.$id ~~ joinedExpenseIDs)
                }
            }
            .with(\.$group)
            .sort(\.$occurredAt, .descending)
            .limit(recentBillsLimit)
            .all()
        guard !expenses.isEmpty else {
            return .init(youAreOwedTotal: 0, youOweTotal: 0, bills: [])
        }
        let expenseIDs = try expenses.map { try $0.requireID() }

        let settlements = try await Settlement.query(on: database)
            .filter(\.$expense.$id ~~ expenseIDs)
            .group(.or) { or in
                or.filter(\.$fromParticipant.$id == myParticipantID)
                or.filter(\.$toParticipant.$id == myParticipantID)
            }
            .all()
        let adjustments = try await SettlementAdjustment.query(on: database)
            .filter(\.$expense.$id ~~ expenseIDs)
            .group(.or) { or in
                or.filter(\.$fromParticipant.$id == myParticipantID)
                or.filter(\.$toParticipant.$id == myParticipantID)
            }
            .all()

        struct SettlementLike {
            let expenseID: UUID
            let fromParticipantID: UUID
            let toParticipantID: UUID
            let amount: Int64
            let status: String
        }
        let mine: [SettlementLike] =
            settlements.map { .init(expenseID: $0.$expense.id, fromParticipantID: $0.$fromParticipant.id, toParticipantID: $0.$toParticipant.id, amount: $0.amount, status: $0.status) }
            + adjustments.map { .init(expenseID: $0.$expense.id, fromParticipantID: $0.$fromParticipant.id, toParticipantID: $0.$toParticipant.id, amount: $0.amount, status: $0.status) }
        let mineByExpense = Dictionary(grouping: mine, by: { $0.expenseID })

        let payerIDs = Array(Set(expenses.map { $0.$paidBy.id }))
        let payerParticipants = try await Participant.query(on: database)
            .filter(\.$id ~~ payerIDs)
            .with(\.$user)
            .all()
        let payerNameByID = try Dictionary(uniqueKeysWithValues: payerParticipants.map {
            (try $0.requireID(), $0.user?.displayName ?? $0.guestName ?? "Guest")
        })

        let myExpenseParticipants = try await ExpenseParticipant.query(on: database)
            .filter(\.$expense.$id ~~ expenseIDs)
            .filter(\.$participant.$id == myParticipantID)
            .all()
        let myExpenseParticipantByExpense = Dictionary(
            uniqueKeysWithValues: myExpenseParticipants.map { ($0.$expense.id, $0) }
        )

        var youAreOwedTotal: Int64 = 0
        var youOweTotal: Int64 = 0
        let bills: [RecentBillResponse] = try expenses.map { expense in
            let related = mineByExpense[try expense.requireID(), default: []]
            var net: Int64 = 0
            var allSettled = true
            for settlement in related {
                let isConfirmed = settlement.status == SettlementStatus.confirmed.rawValue
                if !isConfirmed { allSettled = false }
                guard !isConfirmed else { continue }
                if settlement.toParticipantID == myParticipantID { net += settlement.amount }
                if settlement.fromParticipantID == myParticipantID { net -= settlement.amount }
            }
            if net > 0 { youAreOwedTotal += net }
            if net < 0 { youOweTotal += -net }

            let expenseID = try expense.requireID()
            let myRow = myExpenseParticipantByExpense[expenseID]
            let needsAction = ExpenseStatus(rawValue: expense.status) == .pendingClaims
                && myRow?.hasActed == false
                && myRow?.rejectedAt == nil

            return .init(
                id: expenseID,
                groupID: expense.$group.id,
                groupName: expense.group?.name,
                title: expense.title,
                occurredAt: expense.occurredAt,
                netAmount: net,
                isSettled: allSettled,
                payerDisplayName: payerNameByID[expense.$paidBy.id] ?? "Guest",
                needsAction: needsAction
            )
        }

        return .init(youAreOwedTotal: youAreOwedTotal, youOweTotal: youOweTotal, bills: bills)
    }
}
