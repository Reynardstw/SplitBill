import Foundation

enum ExpenseCalculator {
    static func calculate(_ input: ExpenseCalculationInput) throws -> ExpenseCalculationResult {
        try validate(input)

        let participantByID = Dictionary(uniqueKeysWithValues: input.participants.map { ($0.id, $0) })
        var itemSubtotals = Dictionary(uniqueKeysWithValues: input.participants.map { ($0.id, Int64(0)) })

        for item in input.items {
            let claimants = try uniqueClaimants(for: item, participantByID: participantByID)
            let recipients = claimants.map {
                MoneyAllocationRecipient(id: $0.id, position: $0.position, weight: 1)
            }
            let shares = try MoneyAllocator.equal(total: item.totalPrice, recipients: recipients)
            for (participantID, share) in shares {
                itemSubtotals[participantID] = try MoneyAllocator.checkedAdd(
                    itemSubtotals[participantID, default: 0],
                    share
                )
            }
        }

        let subtotal = try MoneyAllocator.checkedSum(itemSubtotals.values)
        let discounts = try discountAllocations(
            input.discount,
            participants: input.participants,
            items: input.items,
            itemSubtotals: itemSubtotals
        )
        let discountTotal = try MoneyAllocator.checkedSum(discounts.values)

        var bases: [UUID: Int64] = [:]
        for participant in input.participants {
            let participantSubtotal = itemSubtotals[participant.id, default: 0]
            let participantDiscount = discounts[participant.id, default: 0]
            guard participantDiscount <= participantSubtotal else {
                throw FinancialError.discountExceedsSubtotal
            }
            bases[participant.id] = participantSubtotal - participantDiscount
        }

        let basisTotal = try MoneyAllocator.checkedSum(bases.values)
        let includedTotal = try MoneyAllocator.checkedAdd(
            input.tax.inclusion == .included ? input.tax.amount : 0,
            input.service.inclusion == .included ? input.service.amount : 0
        )
        guard includedTotal <= basisTotal else {
            throw FinancialError.includedChargesExceedBasis
        }

        let weightedParticipants = input.participants.map {
            MoneyAllocationRecipient(id: $0.id, position: $0.position, weight: bases[$0.id, default: 0])
        }
        let taxAllocations = try MoneyAllocator.proportional(
            total: input.tax.amount,
            recipients: weightedParticipants
        )
        let serviceAllocations = try MoneyAllocator.proportional(
            total: input.service.amount,
            recipients: weightedParticipants
        )

        var participantTotals: [ParticipantTotal] = []
        for participant in input.participants.sorted(by: participantOrder) {
            let basis = bases[participant.id, default: 0]
            let tax = taxAllocations[participant.id, default: 0]
            let service = serviceAllocations[participant.id, default: 0]
            var total = basis
            if input.tax.inclusion == .excluded {
                total = try MoneyAllocator.checkedAdd(total, tax)
            }
            if input.service.inclusion == .excluded {
                total = try MoneyAllocator.checkedAdd(total, service)
            }
            participantTotals.append(
                ParticipantTotal(
                    participantID: participant.id,
                    itemSubtotal: itemSubtotals[participant.id, default: 0],
                    discount: discounts[participant.id, default: 0],
                    postDiscountBasis: basis,
                    tax: tax,
                    service: service,
                    total: total
                )
            )
        }

        let calculatedTotal = try MoneyAllocator.checkedSum(participantTotals.map(\.total))
        guard calculatedTotal == input.declaredTotal else {
            throw FinancialError.declaredTotalMismatch(
                expected: calculatedTotal,
                actual: input.declaredTotal
            )
        }

        return ExpenseCalculationResult(
            participantTotals: participantTotals,
            itemSubtotal: subtotal,
            discount: discountTotal,
            tax: input.tax.amount,
            service: input.service.amount,
            total: calculatedTotal
        )
    }

    private static func validate(_ input: ExpenseCalculationInput) throws {
        guard input.declaredTotal >= 0,
              input.discount.amount >= 0,
              input.tax.amount >= 0,
              input.service.amount >= 0,
              input.items.allSatisfy({ $0.totalPrice >= 0 }) else {
            throw FinancialError.negativeAmount
        }

        var ids = Set<UUID>()
        for participant in input.participants where !ids.insert(participant.id).inserted {
            throw FinancialError.duplicateParticipant(participant.id)
        }
    }

    private static func uniqueClaimants(
        for item: FinancialItem,
        participantByID: [UUID: FinancialParticipant]
    ) throws -> [FinancialParticipant] {
        guard !item.claimantIDs.isEmpty else {
            throw FinancialError.unclaimedItem(item.id)
        }

        var seen = Set<UUID>()
        return try item.claimantIDs.map { participantID in
            guard seen.insert(participantID).inserted else {
                throw FinancialError.duplicateClaimant(
                    itemID: item.id,
                    participantID: participantID
                )
            }
            guard let participant = participantByID[participantID] else {
                throw FinancialError.unknownParticipant(participantID)
            }
            return participant
        }
    }

    private static func discountAllocations(
        _ discount: DiscountAllocation,
        participants: [FinancialParticipant],
        items: [FinancialItem],
        itemSubtotals: [UUID: Int64]
    ) throws -> [UUID: Int64] {
        let amount = discount.amount
        let totalSubtotal = try MoneyAllocator.checkedSum(itemSubtotals.values)
        guard amount <= totalSubtotal else {
            throw FinancialError.discountExceedsSubtotal
        }

        switch discount {
        case .none:
            return Dictionary(uniqueKeysWithValues: participants.map { ($0.id, 0) })
        case .proportional:
            return try MoneyAllocator.proportional(
                total: amount,
                recipients: participants.map {
                    MoneyAllocationRecipient(
                        id: $0.id,
                        position: $0.position,
                        weight: itemSubtotals[$0.id, default: 0]
                    )
                }
            )
        case .equal:
            return try cappedEqualDiscount(
                amount: amount,
                participants: participants,
                capacities: itemSubtotals
            )
        case .itemSpecific(_, let selectedItemIDs):
            return try itemSpecificDiscount(
                amount: amount,
                selectedItemIDs: selectedItemIDs,
                participants: participants,
                items: items
            )
        case .manual(_, let allocations):
            let knownIDs = Set(participants.map(\.id))
            guard Set(allocations.keys).isSubset(of: knownIDs),
                  allocations.values.allSatisfy({ $0 >= 0 }),
                  try MoneyAllocator.checkedSum(allocations.values) == amount else {
                throw FinancialError.invalidManualDiscount
            }
            for participant in participants
            where allocations[participant.id, default: 0] > itemSubtotals[participant.id, default: 0] {
                throw FinancialError.invalidManualDiscount
            }
            return Dictionary(uniqueKeysWithValues: participants.map {
                ($0.id, allocations[$0.id, default: 0])
            })
        }
    }

    private static func cappedEqualDiscount(
        amount: Int64,
        participants: [FinancialParticipant],
        capacities: [UUID: Int64]
    ) throws -> [UUID: Int64] {
        var result = Dictionary(uniqueKeysWithValues: participants.map { ($0.id, Int64(0)) })
        var remaining = amount

        while remaining > 0 {
            let eligible = participants.filter {
                result[$0.id, default: 0] < capacities[$0.id, default: 0]
            }
            guard !eligible.isEmpty else {
                throw FinancialError.discountExceedsSubtotal
            }

            let proposed = try MoneyAllocator.equal(
                total: remaining,
                recipients: eligible.map {
                    MoneyAllocationRecipient(id: $0.id, position: $0.position, weight: 1)
                }
            )
            var distributed: Int64 = 0
            for participant in eligible {
                let capacity = capacities[participant.id, default: 0] - result[participant.id, default: 0]
                let accepted = min(capacity, proposed[participant.id, default: 0])
                result[participant.id, default: 0] += accepted
                distributed = try MoneyAllocator.checkedAdd(distributed, accepted)
            }
            guard distributed > 0 else {
                throw FinancialError.discountExceedsSubtotal
            }
            remaining -= distributed
        }

        return result
    }

    private static func itemSpecificDiscount(
        amount: Int64,
        selectedItemIDs: Set<UUID>,
        participants: [FinancialParticipant],
        items: [FinancialItem]
    ) throws -> [UUID: Int64] {
        let selectedItems = items.filter { selectedItemIDs.contains($0.id) }
        guard !selectedItems.isEmpty || amount == 0 else {
            throw FinancialError.invalidItemSpecificDiscount
        }
        let selectedTotal = try MoneyAllocator.checkedSum(selectedItems.map(\.totalPrice))
        guard amount <= selectedTotal else {
            throw FinancialError.invalidItemSpecificDiscount
        }

        let itemDiscounts = try MoneyAllocator.proportional(
            total: amount,
            recipients: selectedItems.map {
                MoneyAllocationRecipient(id: $0.id, position: $0.position, weight: $0.totalPrice)
            }
        )
        let participantByID = Dictionary(uniqueKeysWithValues: participants.map { ($0.id, $0) })
        var result = Dictionary(uniqueKeysWithValues: participants.map { ($0.id, Int64(0)) })

        for item in selectedItems {
            let claimants = try uniqueClaimants(for: item, participantByID: participantByID)
            let claimantDiscounts = try MoneyAllocator.equal(
                total: itemDiscounts[item.id, default: 0],
                recipients: claimants.map {
                    MoneyAllocationRecipient(id: $0.id, position: $0.position, weight: 1)
                }
            )
            for (participantID, participantDiscount) in claimantDiscounts {
                result[participantID] = try MoneyAllocator.checkedAdd(
                    result[participantID, default: 0],
                    participantDiscount
                )
            }
        }

        return result
    }

    private static func participantOrder(
        _ lhs: FinancialParticipant,
        _ rhs: FinancialParticipant
    ) -> Bool {
        if lhs.position != rhs.position {
            return lhs.position < rhs.position
        }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}

