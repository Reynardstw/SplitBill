import Fluent
import Foundation
import SQLKit
import Vapor

struct ExpenseFinalizationService: Sendable {
    func attempt(
        expenseID: UUID,
        now: Date = .init(),
        actorID: UUID?,
        on database: any Database
    ) async throws -> Expense {
        try await database.transaction { transaction in
            guard let sql = transaction as? any SQLDatabase else {
                throw APIError(status: .internalServerError, code: "database_capability_missing", message: "Database tidak mendukung finalization lock.")
            }
            try await sql.raw("SELECT pg_advisory_xact_lock(hashtextextended(\(bind: expenseID.uuidString), 1))").run()

            guard let expense = try await Expense.find(expenseID, on: transaction) else {
                throw APIError(status: .notFound, code: "expense_not_found", message: "Expense tidak ditemukan.")
            }
            guard ExpenseStatus(rawValue: expense.status) != .final else { return expense }

            let participants = try await ExpenseParticipant.query(on: transaction)
                .filter(\.$expense.$id == expenseID)
                .with(\.$participant) { participant in participant.with(\.$user) }
                .sort(\.$position, .ascending)
                .all()
            let items = try await ExpenseItem.query(on: transaction)
                .filter(\.$expense.$id == expenseID)
                .sort(\.$position, .ascending)
                .all()
            let itemIDs = try items.map { try $0.requireID() }
            var claims = try await ItemClaim.query(on: transaction)
                .filter(\.$item.$id ~~ itemIDs)
                .all()
            var claimsByItem = Dictionary(grouping: claims, by: { $0.$item.id })
            let timedOut = now >= expense.claimTimeoutAt

            if timedOut {
                for item in items where claimsByItem[try item.requireID(), default: []].isEmpty {
                    for participant in participants {
                        try await ItemClaim(
                            itemID: item.requireID(),
                            participantID: participant.participant.requireID(),
                            assignedBy: nil
                        ).save(on: transaction)
                    }
                }
                claims = try await ItemClaim.query(on: transaction)
                    .filter(\.$item.$id ~~ itemIDs)
                    .all()
                claimsByItem = Dictionary(grouping: claims, by: { $0.$item.id })
            }

            let everyItemClaimed = try items.allSatisfy {
                !claimsByItem[try $0.requireID(), default: []].isEmpty
            }
            let everyAccountActed = participants.allSatisfy {
                $0.participant.user == nil || $0.hasActed
            }
            guard everyItemClaimed, timedOut || everyAccountActed else { return expense }

            let calculationInput = try await makeCalculationInput(
                expense: expense,
                participants: participants,
                items: items,
                claimsByItem: claimsByItem,
                on: transaction
            )
            let calculation: ExpenseCalculationResult
            do {
                calculation = try ExpenseCalculator.calculate(calculationInput)
            } catch let error as FinancialError {
                throw APIError(status: .unprocessableEntity, code: "expense_not_balanced", message: String(describing: error))
            }

            let payerID = expense.$paidBy.id
            let positions = Dictionary(uniqueKeysWithValues: participants.map { ($0.$participant.id, $0.position) })
            let balances = try calculation.participantTotals.map { total -> BalanceEntry in
                let paid = total.participantID == payerID ? expense.declaredTotal : 0
                return try .init(
                    participantID: total.participantID,
                    amount: MoneyAllocator.checkedAdd(paid, -total.total),
                    position: positions[total.participantID, default: 0]
                )
            }
            let debts = try DebtSimplifier.simplify(balances)
            for debt in debts {
                try await Settlement(
                    expenseID: expenseID,
                    from: debt.fromParticipantID,
                    to: debt.toParticipantID,
                    amount: debt.amount,
                    financialVersion: expense.financialVersion
                ).save(on: transaction)
            }

            expense.status = ExpenseStatus.final.rawValue
            expense.editLocked = true
            expense.finalizedAt = now
            try await expense.update(on: transaction)

            let audit = ExpenseEditLog()
            audit.$expense.id = expenseID
            audit.$actor.id = actorID
            audit.actorKind = actorID == nil ? "system" : "user"
            audit.field = "status"
            audit.oldValue = ExpenseStatus.pendingClaims.rawValue
            audit.newValue = ExpenseStatus.final.rawValue
            audit.financialVersion = expense.financialVersion
            try await audit.save(on: transaction)
            return expense
        }
    }

    func finalizeTimedOutExpenses(now: Date = .init(), on database: any Database) async throws {
        let dueIDs = try await Expense.query(on: database)
            .filter(\.$status == ExpenseStatus.pendingClaims.rawValue)
            .filter(\.$claimTimeoutAt <= now)
            .all(\.$id)
        for expenseID in dueIDs {
            _ = try await attempt(expenseID: expenseID, now: now, actorID: nil, on: database)
        }
    }

    private func makeCalculationInput(
        expense: Expense,
        participants: [ExpenseParticipant],
        items: [ExpenseItem],
        claimsByItem: [UUID: [ItemClaim]],
        on database: any Database
    ) async throws -> ExpenseCalculationInput {
        let financialParticipants = participants.map {
            FinancialParticipant(id: $0.$participant.id, position: $0.position)
        }
        let financialItems = try items.map { item in
            let itemID = try item.requireID()
            return FinancialItem(
                id: itemID,
                name: item.name,
                totalPrice: item.totalPrice,
                position: item.position,
                claimantIDs: claimsByItem[itemID, default: []].map { $0.$participant.id }
            )
        }
        let discount = try await discountAllocation(expense: expense, on: database)
        return .init(
            participants: financialParticipants,
            items: financialItems,
            discount: discount,
            tax: .init(amount: expense.taxAmount, inclusion: expense.taxIncluded ? .included : .excluded),
            service: .init(amount: expense.serviceAmount, inclusion: expense.serviceIncluded ? .included : .excluded),
            declaredTotal: expense.declaredTotal
        )
    }

    private func discountAllocation(expense: Expense, on database: any Database) async throws -> DiscountAllocation {
        guard expense.discountAmount > 0 else { return .none }
        let rows = try await ExpenseDiscountAllocation.query(on: database)
            .filter(\.$expense.$id == expense.requireID())
            .all()
        switch StoredDiscountMode(rawValue: expense.discountMode) ?? .proportional {
        case .proportional:
            return .proportional(amount: expense.discountAmount)
        case .equal:
            return .equal(amount: expense.discountAmount)
        case .itemSpecific:
            return .itemSpecific(amount: expense.discountAmount, itemIDs: Set(rows.compactMap { $0.$item.id }))
        case .manual:
            return .manual(
                amount: expense.discountAmount,
                allocations: Dictionary(uniqueKeysWithValues: rows.compactMap { row in
                    row.$participant.id.map { ($0, row.amount) }
                })
            )
        }
    }
}
