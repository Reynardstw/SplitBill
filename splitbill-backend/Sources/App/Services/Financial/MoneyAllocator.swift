import Foundation

struct MoneyAllocationRecipient: Sendable, Hashable {
    let id: UUID
    let position: Int
    let weight: Int64
}

enum MoneyAllocator {
    static func equal(
        total: Int64,
        recipients: [MoneyAllocationRecipient]
    ) throws -> [UUID: Int64] {
        guard total >= 0 else {
            throw FinancialError.negativeAmount
        }
        guard !recipients.isEmpty else {
            if total == 0 {
                return [:]
            }
            throw FinancialError.emptyRecipients
        }

        let sortedRecipients = recipients.sorted(by: stableOrder)
        let count = Int64(sortedRecipients.count)
        let quotient = total / count
        let remainder = total % count
        var result: [UUID: Int64] = [:]

        for (index, recipient) in sortedRecipients.enumerated() {
            result[recipient.id] = quotient + (Int64(index) < remainder ? 1 : 0)
        }

        return result
    }

    static func proportional(
        total: Int64,
        recipients: [MoneyAllocationRecipient]
    ) throws -> [UUID: Int64] {
        guard total >= 0 else {
            throw FinancialError.negativeAmount
        }
        guard !recipients.isEmpty else {
            if total == 0 {
                return [:]
            }
            throw FinancialError.emptyRecipients
        }
        guard recipients.allSatisfy({ $0.weight >= 0 }) else {
            throw FinancialError.negativeWeight
        }

        let totalWeight = try checkedSum(recipients.map(\.weight))
        guard totalWeight > 0 else {
            if total == 0 {
                return Dictionary(uniqueKeysWithValues: recipients.map { ($0.id, 0) })
            }
            throw FinancialError.zeroTotalWeight
        }

        struct Share {
            let recipient: MoneyAllocationRecipient
            let floor: Int64
            let remainder: Int64
        }

        var allocated: Int64 = 0
        var shares: [Share] = []
        for recipient in recipients {
            let (product, overflow) = total.multipliedReportingOverflow(by: recipient.weight)
            guard !overflow else {
                throw FinancialError.arithmeticOverflow
            }
            let floor = product / totalWeight
            let remainder = product % totalWeight
            allocated = try checkedAdd(allocated, floor)
            shares.append(Share(recipient: recipient, floor: floor, remainder: remainder))
        }

        let missing = total - allocated
        let ranked = shares.sorted { lhs, rhs in
            if lhs.remainder != rhs.remainder {
                return lhs.remainder > rhs.remainder
            }
            return stableOrder(lhs.recipient, rhs.recipient)
        }

        var result = Dictionary(uniqueKeysWithValues: shares.map { ($0.recipient.id, $0.floor) })
        for index in 0..<Int(missing) {
            let recipient = ranked[index].recipient
            result[recipient.id, default: 0] += 1
        }

        return result
    }

    static func checkedSum(_ values: some Sequence<Int64>) throws -> Int64 {
        try values.reduce(0) { partial, value in
            try checkedAdd(partial, value)
        }
    }

    static func checkedAdd(_ lhs: Int64, _ rhs: Int64) throws -> Int64 {
        let (result, overflow) = lhs.addingReportingOverflow(rhs)
        guard !overflow else {
            throw FinancialError.arithmeticOverflow
        }
        return result
    }

    private static func stableOrder(
        _ lhs: MoneyAllocationRecipient,
        _ rhs: MoneyAllocationRecipient
    ) -> Bool {
        if lhs.position != rhs.position {
            return lhs.position < rhs.position
        }
        return lhs.id.uuidString < rhs.id.uuidString
    }
}

