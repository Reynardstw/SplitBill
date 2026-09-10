import Fluent
import Foundation
import Vapor

struct ExpenseCreationService: Sendable {
    private let standalone = StandaloneParticipantService()

    /// `groupID` nil berarti bill lepas: pesertanya rakitan sendiri (teman/tamu),
    /// bukan satu grup utuh, jadi keabsahan peserta diperiksa lewat pertemanan
    /// dan kepemilikan guest, bukan lewat keanggotaan grup.
    func create(groupID: UUID?, input: CreateExpenseRequest, actorID: UUID, on database: any Database) async throws -> Expense {
        try validate(input)
        let amounts: ResolvedExpenseAmounts
        do {
            amounts = try ExpenseAmountResolver.resolve(
                items: input.items,
                discount: input.discount,
                tax: input.tax,
                service: input.service,
                declaredTotal: input.declaredTotal
            )
        } catch let error as FinancialError {
            throw APIError(status: .unprocessableEntity, code: "financial_input_invalid", message: String(describing: error))
        }

        if let key = input.idempotencyKey,
           let existing = try await Expense.query(on: database)
               .filter(\.$creator.$id == actorID)
               .filter(\.$idempotencyKey == key)
               .first()
        {
            return existing
        }

        do {
            return try await database.transaction { transaction in
                let participantIDs: [UUID]

                if let groupID {
                    let groupMembers = try await GroupMember.query(on: transaction)
                        .filter(\.$group.$id == groupID)
                        .filter(\.$status == GroupMemberStatus.accepted.rawValue)
                        .with(\.$participant)
                        .sort(\.$createdAt, .ascending)
                        .all()
                    guard !groupMembers.isEmpty,
                          groupMembers.contains(where: { $0.participant.$user.id == actorID })
                    else {
                        throw APIError(status: .notFound, code: "group_not_found", message: "Group not found.")
                    }

                    let allParticipantIDs = try groupMembers.map { try $0.participant.requireID() }
                    let selected = input.participantIDs ?? allParticipantIDs
                    guard !selected.isEmpty,
                          Set(selected).count == selected.count,
                          Set(selected).isSubset(of: Set(allParticipantIDs)),
                          selected.contains(input.paidByParticipantID)
                    else {
                        throw APIError(status: .badRequest, code: "invalid_expense_participants", message: "Invalid expense participants.")
                    }
                    participantIDs = selected
                } else {
                    guard let selected = input.participantIDs,
                          Set(selected).count == selected.count,
                          selected.contains(input.paidByParticipantID)
                    else {
                        throw APIError(status: .badRequest, code: "invalid_expense_participants", message: "Invalid expense participants.")
                    }
                    guard selected.count >= 2 else {
                        throw APIError(status: .badRequest, code: "standalone_needs_two_participants", message: "A bill without a group needs at least two participants.")
                    }

                    let newGuests = input.guests ?? []
                    let newGuestIDs = Set(newGuests.map(\.id))
                    guard newGuestIDs.count == newGuests.count, newGuestIDs.isSubset(of: Set(selected)) else {
                        throw APIError(status: .badRequest, code: "invalid_expense_participants", message: "Invalid expense participants.")
                    }

                    _ = try await self.standalone.createGuests(newGuests, actorID: actorID, on: transaction)
                    try await self.standalone.validateExisting(
                        participantIDs: selected.filter { !newGuestIDs.contains($0) },
                        actorID: actorID,
                        on: transaction
                    )

                    // Pembuat bill lepas selalu ikut patungan -- tanpa syarat ini
                    // seseorang bisa membuat tagihan atas nama orang lain saja.
                    let actorParticipantID = try await Participant.query(on: transaction)
                        .filter(\.$user.$id == actorID)
                        .first()?
                        .requireID()
                    guard let actorParticipantID, selected.contains(actorParticipantID) else {
                        throw APIError(status: .badRequest, code: "creator_must_participate", message: "You must be one of the participants.")
                    }
                    participantIDs = selected
                }

            let expense = Expense()
            expense.$group.id = groupID
            expense.$paidBy.id = input.paidByParticipantID
            expense.$creator.id = actorID
            expense.title = input.title.trimmingCharacters(in: .whitespacesAndNewlines)
            expense.status = ExpenseStatus.pendingClaims.rawValue
            expense.editLocked = false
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
            expense.claimTimeoutAt = Date().addingTimeInterval(48 * 60 * 60)
            expense.financialVersion = 1
            expense.idempotencyKey = input.idempotencyKey
            try await expense.save(on: transaction)
            let expenseID = try expense.requireID()

            for (position, participantID) in participantIDs.enumerated() {
                try await ExpenseParticipant(
                    expenseID: expenseID,
                    participantID: participantID,
                    position: position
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
                try await item.save(on: transaction)
                savedItems.append(item)
            }

            try await saveDiscountAllocations(
                input.discount,
                amount: amounts.discount,
                expenseID: expenseID,
                participantIDs: Set(participantIDs),
                items: savedItems,
                on: transaction
            )
                return expense
            }
        } catch let error as any DatabaseError where error.isConstraintFailure {
            if let key = input.idempotencyKey,
               let existing = try await Expense.query(on: database)
                .filter(\.$creator.$id == actorID)
                .filter(\.$idempotencyKey == key)
                .first()
            {
                return existing
            }
            throw APIError(status: .conflict, code: "expense_conflict", message: "This expense conflicts with another change. Reload and try again.")
        }
    }

    private func validate(_ input: CreateExpenseRequest) throws {
        let title = input.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (2...120).contains(title.count), !input.items.isEmpty, input.items.count <= 200,
              input.declaredTotal >= 0,
              input.items.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && $0.quantity > 0 && $0.totalPrice >= 0 })
        else {
            throw APIError(status: .badRequest, code: "invalid_expense", message: "Invalid expense data.")
        }
        if let key = input.idempotencyKey, !(8...128).contains(key.count) {
            throw APIError(status: .badRequest, code: "invalid_idempotency_key", message: "Invalid idempotency key.")
        }
    }

    private func saveDiscountAllocations(
        _ discount: CreateDiscountRequest?,
        amount: Int64,
        expenseID: UUID,
        participantIDs: Set<UUID>,
        items: [ExpenseItem],
        on database: any Database
    ) async throws {
        guard let discount, amount > 0 else { return }
        switch discount.mode {
        case .proportional, .equal:
            return
        case .itemSpecific:
            let positions = discount.itemPositions ?? []
            guard !positions.isEmpty, Set(positions).count == positions.count,
                  positions.allSatisfy({ items.indices.contains($0) })
            else {
                throw APIError(status: .badRequest, code: "invalid_discount_items", message: "Invalid discount items.")
            }
            let selected = positions.map { items[$0] }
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
            let manual = discount.manualAllocations ?? []
            guard !manual.isEmpty,
                  Set(manual.map(\.participantID)).count == manual.count,
                  Set(manual.map(\.participantID)).isSubset(of: participantIDs),
                  manual.allSatisfy({ $0.amount >= 0 }),
                  try MoneyAllocator.checkedSum(manual.map(\.amount)) == amount
            else {
                throw APIError(status: .badRequest, code: "invalid_manual_discount", message: "Invalid manual discount allocation.")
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
