import Fluent
import Foundation
import SQLKit
import Vapor

struct FinalExpenseEditService: Sendable {
    func edit(
        expenseID: UUID,
        input: EditFinalExpenseRequest,
        actorID: UUID,
        on database: any Database
    ) async throws -> Expense {
        try await database.transaction { transaction in
            guard let sql = transaction as? any SQLDatabase else {
                throw APIError(status: .internalServerError, code: "database_capability_missing", message: "Database does not support expense edit lock.")
            }
            try await sql.raw("SELECT pg_advisory_xact_lock(hashtextextended(\(bind: expenseID.uuidString), 1))").run()
            guard let expense = try await Expense.query(on: transaction)
                .filter(\.$id == expenseID)
                .with(\.$group)
                .first(),
                  ExpenseStatus(rawValue: expense.status) == .final,
                  expense.$creator.id == actorID || expense.group?.$creator.id == actorID
            else {
                throw APIError(status: .forbidden, code: "expense_edit_not_allowed", message: "Only the expense creator or a group admin can edit a finalized expense.")
            }

            let normalizedItems = input.items.map {
                CreateExpenseItemRequest(name: $0.name, quantity: $0.quantity, totalPrice: $0.totalPrice)
            }
            let amounts: ResolvedExpenseAmounts
            do {
                amounts = try ExpenseAmountResolver.resolve(
                    items: normalizedItems,
                    discount: input.discount,
                    tax: input.tax,
                    service: input.service,
                    declaredTotal: input.declaredTotal
                )
            } catch let error as FinancialError {
                throw APIError(status: .unprocessableEntity, code: "financial_input_invalid", message: String(describing: error))
            }
            try validate(input)

            // Bill lepas tidak punya daftar anggota grup sebagai acuan, jadi
            // peserta yang boleh dipakai saat edit dibatasi pada peserta bill
            // itu sendiri -- menambah orang baru harus lewat alur pembuatan.
            let groupParticipantIDs: Set<UUID>
            if let groupID = expense.$group.id {
                groupParticipantIDs = Set(try await GroupMember.query(on: transaction)
                    .filter(\.$group.$id == groupID)
                    .filter(\.$status == GroupMemberStatus.accepted.rawValue)
                    .all(\.$participant.$id))
            } else {
                groupParticipantIDs = Set(try await ExpenseParticipant.query(on: transaction)
                    .filter(\.$expense.$id == expenseID)
                    .all(\.$participant.$id))
            }
            let participantIDs = Set(input.participantIDs)
            guard participantIDs.count == input.participantIDs.count,
                  participantIDs.isSubset(of: groupParticipantIDs),
                  participantIDs.contains(input.paidByParticipantID),
                  input.items.allSatisfy({
                      !$0.claimantIDs.isEmpty &&
                      Set($0.claimantIDs).count == $0.claimantIDs.count &&
                      Set($0.claimantIDs).isSubset(of: participantIDs)
                  })
            else {
                throw APIError(status: .badRequest, code: "invalid_expense_participants", message: "Invalid participants or claimants in the edit.")
            }

            let generatedItemIDs = input.items.map { _ in UUID() }
            let financialParticipants = input.participantIDs.enumerated().map {
                FinancialParticipant(id: $0.element, position: $0.offset)
            }
            let financialItems = zip(input.items.indices, input.items).map { index, item in
                FinancialItem(
                    id: generatedItemIDs[index],
                    name: item.name,
                    totalPrice: item.totalPrice,
                    position: index,
                    claimantIDs: item.claimantIDs
                )
            }
            let discount = try makeDiscount(
                request: input.discount,
                amount: amounts.discount,
                itemIDs: generatedItemIDs
            )
            let calculation: ExpenseCalculationResult
            do {
                calculation = try ExpenseCalculator.calculate(
                    .init(
                        participants: financialParticipants,
                        items: financialItems,
                        discount: discount,
                        tax: .init(amount: amounts.tax, inclusion: input.tax?.included == true ? .included : .excluded),
                        service: .init(amount: amounts.service, inclusion: input.service?.included == true ? .included : .excluded),
                        declaredTotal: input.declaredTotal
                    )
                )
            } catch let error as FinancialError {
                throw APIError(status: .unprocessableEntity, code: "expense_not_balanced", message: String(describing: error))
            }

            let oldVersion = expense.financialVersion
            let oldTotal = expense.declaredTotal
            let newVersion = oldVersion + 1
            let confirmedSettlements = try await Settlement.query(on: transaction)
                .filter(\.$expense.$id == expenseID)
                .filter(\.$status == SettlementStatus.confirmed.rawValue)
                .all()
            let confirmedAdjustments = try await SettlementAdjustment.query(on: transaction)
                .filter(\.$expense.$id == expenseID)
                .filter(\.$status == SettlementStatus.confirmed.rawValue)
                .all()

            try await Settlement.query(on: transaction)
                .filter(\.$expense.$id == expenseID)
                .filter(\.$status != SettlementStatus.confirmed.rawValue)
                .delete()
            try await SettlementAdjustment.query(on: transaction)
                .filter(\.$expense.$id == expenseID)
                .filter(\.$status != SettlementStatus.confirmed.rawValue)
                .delete()

            var balances = Dictionary(uniqueKeysWithValues: try calculation.participantTotals.map { total in
                let paid = total.participantID == input.paidByParticipantID ? input.declaredTotal : 0
                return (total.participantID, try MoneyAllocator.checkedAdd(paid, -total.total))
            })
            for payment in confirmedSettlements {
                try applyConfirmedPayment(from: payment.$fromParticipant.id, to: payment.$toParticipant.id, amount: payment.amount, balances: &balances)
            }
            for payment in confirmedAdjustments {
                try applyConfirmedPayment(from: payment.$fromParticipant.id, to: payment.$toParticipant.id, amount: payment.amount, balances: &balances)
            }
            let positions = Dictionary(uniqueKeysWithValues: input.participantIDs.enumerated().map { ($0.element, $0.offset) })
            let remainingDebts = try DebtSimplifier.simplify(input.participantIDs.map {
                BalanceEntry(participantID: $0, amount: balances[$0, default: 0], position: positions[$0, default: 0])
            })
            let hasConfirmedHistory = !confirmedSettlements.isEmpty || !confirmedAdjustments.isEmpty

            try await ExpenseDiscountAllocation.query(on: transaction)
                .filter(\.$expense.$id == expenseID)
                .delete()
            try await ExpenseItem.query(on: transaction)
                .filter(\.$expense.$id == expenseID)
                .delete()
            try await ExpenseParticipant.query(on: transaction)
                .filter(\.$expense.$id == expenseID)
                .delete()

            update(expense: expense, from: input, amounts: amounts, financialVersion: newVersion)
            try await expense.update(on: transaction)
            for (position, participantID) in input.participantIDs.enumerated() {
                try await ExpenseParticipant(
                    expenseID: expenseID,
                    participantID: participantID,
                    position: position,
                    hasActed: true
                ).save(on: transaction)
            }
            var savedItems: [ExpenseItem] = []
            for (position, itemInput) in input.items.enumerated() {
                let item = ExpenseItem(
                    expenseID: expenseID,
                    name: itemInput.name.trimmingCharacters(in: .whitespacesAndNewlines),
                    quantity: itemInput.quantity,
                    totalPrice: itemInput.totalPrice,
                    position: position
                )
                item.id = generatedItemIDs[position]
                try await item.save(on: transaction)
                savedItems.append(item)
                for claimantID in itemInput.claimantIDs {
                    try await ItemClaim(itemID: generatedItemIDs[position], participantID: claimantID, assignedBy: actorID).save(on: transaction)
                }
            }
            try await saveDiscountRows(
                request: input.discount,
                amount: amounts.discount,
                expenseID: expenseID,
                participantIDs: participantIDs,
                items: savedItems,
                on: transaction
            )

            for debt in remainingDebts {
                if hasConfirmedHistory {
                    let adjustment = SettlementAdjustment()
                    adjustment.$expense.id = expenseID
                    adjustment.$fromParticipant.id = debt.fromParticipantID
                    adjustment.$toParticipant.id = debt.toParticipantID
                    adjustment.amount = debt.amount
                    adjustment.status = SettlementStatus.pending.rawValue
                    adjustment.financialVersion = newVersion
                    try await adjustment.save(on: transaction)
                } else {
                    try await Settlement(
                        expenseID: expenseID,
                        from: debt.fromParticipantID,
                        to: debt.toParticipantID,
                        amount: debt.amount,
                        financialVersion: newVersion
                    ).save(on: transaction)
                }
            }

            let audit = ExpenseEditLog()
            audit.$expense.id = expenseID
            audit.$actor.id = actorID
            audit.actorKind = "user"
            audit.field = "financial_snapshot"
            audit.oldValue = "version:\(oldVersion),total:\(oldTotal)"
            audit.newValue = "version:\(newVersion),total:\(input.declaredTotal)"
            audit.financialVersion = newVersion
            try await audit.save(on: transaction)
            return expense
        }
    }

    private func validate(_ input: EditFinalExpenseRequest) throws {
        let title = input.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (2...120).contains(title.count),
              !input.participantIDs.isEmpty,
              !input.items.isEmpty,
              input.items.count <= 200,
              input.items.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.quantity > 0 && $0.totalPrice >= 0 })
        else {
            throw APIError(status: .badRequest, code: "invalid_expense_edit", message: "Invalid expense edit data.")
        }
    }

    private func makeDiscount(request: CreateDiscountRequest?, amount: Int64, itemIDs: [UUID]) throws -> DiscountAllocation {
        guard let request, amount > 0 else { return .none }
        switch request.mode {
        case .proportional: return .proportional(amount: amount)
        case .equal: return .equal(amount: amount)
        case .itemSpecific:
            let positions = request.itemPositions ?? []
            guard !positions.isEmpty,
                  Set(positions).count == positions.count,
                  positions.allSatisfy({ itemIDs.indices.contains($0) }) else {
                throw APIError(status: .badRequest, code: "invalid_discount_items", message: "Invalid discount items.")
            }
            return .itemSpecific(amount: amount, itemIDs: Set(positions.map { itemIDs[$0] }))
        case .manual:
            let allocations = request.manualAllocations ?? []
            guard !allocations.isEmpty,
                  Set(allocations.map(\.participantID)).count == allocations.count,
                  allocations.allSatisfy({ $0.amount >= 0 }),
                  try MoneyAllocator.checkedSum(allocations.map(\.amount)) == amount
            else {
                throw APIError(status: .badRequest, code: "invalid_manual_discount", message: "Invalid manual discount allocation.")
            }
            return .manual(
                amount: amount,
                allocations: Dictionary(uniqueKeysWithValues: allocations.map { ($0.participantID, $0.amount) })
            )
        }
    }

    private func applyConfirmedPayment(
        from: UUID,
        to: UUID,
        amount: Int64,
        balances: inout [UUID: Int64]
    ) throws {
        guard balances[from] != nil, balances[to] != nil else {
            throw APIError(status: .unprocessableEntity, code: "confirmed_participant_removed", message: "A participant with a confirmed settlement cannot be removed.")
        }
        balances[from] = try MoneyAllocator.checkedAdd(balances[from, default: 0], amount)
        balances[to] = try MoneyAllocator.checkedAdd(balances[to, default: 0], -amount)
    }

    private func update(
        expense: Expense,
        from input: EditFinalExpenseRequest,
        amounts: ResolvedExpenseAmounts,
        financialVersion: Int
    ) {
        expense.$paidBy.id = input.paidByParticipantID
        expense.title = input.title.trimmingCharacters(in: .whitespacesAndNewlines)
        expense.declaredTotal = input.declaredTotal
        expense.discountMode = (input.discount?.mode ?? .proportional).rawValue
        expense.discountInputKind = (input.discount?.inputKind ?? .nominal).rawValue
        expense.discountInputValue = input.discount?.value ?? 0
        expense.discountAmount = amounts.discount
        expense.taxInputKind = (input.tax?.inputKind ?? .nominal).rawValue
        expense.taxInputValue = input.tax?.value ?? 0
        expense.taxAmount = amounts.tax
        expense.taxIncluded = input.tax?.included ?? false
        expense.serviceInputKind = (input.service?.inputKind ?? .nominal).rawValue
        expense.serviceInputValue = input.service?.value ?? 0
        expense.serviceAmount = amounts.service
        expense.serviceIncluded = input.service?.included ?? false
        expense.occurredAt = input.occurredAt
        expense.finalizedAt = Date()
        expense.financialVersion = financialVersion
    }

    private func saveDiscountRows(
        request: CreateDiscountRequest?,
        amount: Int64,
        expenseID: UUID,
        participantIDs: Set<UUID>,
        items: [ExpenseItem],
        on database: any Database
    ) async throws {
        guard let request, amount > 0 else { return }
        switch request.mode {
        case .proportional, .equal:
            return
        case .itemSpecific:
            let selected = (request.itemPositions ?? []).map { items[$0] }
            guard amount <= (try MoneyAllocator.checkedSum(selected.map(\.totalPrice))) else {
                throw APIError(status: .unprocessableEntity, code: "discount_exceeds_selected_items", message: "Discount exceeds the subtotal of the selected items.")
            }
            let recipients = try selected.map {
                MoneyAllocationRecipient(id: try $0.requireID(), position: $0.position, weight: $0.totalPrice)
            }
            let allocations = try MoneyAllocator.proportional(total: amount, recipients: recipients)
            for item in selected {
                let row = ExpenseDiscountAllocation()
                row.$expense.id = expenseID
                row.$item.id = try item.requireID()
                row.amount = allocations[try item.requireID(), default: 0]
                try await row.save(on: database)
            }
        case .manual:
            let manual = request.manualAllocations ?? []
            guard Set(manual.map(\.participantID)).isSubset(of: participantIDs) else {
                throw APIError(status: .badRequest, code: "invalid_manual_discount", message: "Invalid manual discount participants.")
            }
            for allocation in manual {
                let row = ExpenseDiscountAllocation()
                row.$expense.id = expenseID
                row.$participant.id = allocation.participantID
                row.amount = allocation.amount
                try await row.save(on: database)
            }
        }
    }
}
