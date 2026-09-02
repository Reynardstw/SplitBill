import Foundation

struct IncludedRateComponent: Sendable, Hashable {
    let id: UUID
    let position: Int
    let basisPoints: Int64
}

enum RateResolver {
    static let fullRate: Int64 = 10_000

    static func excludedAmount(base: Int64, basisPoints: Int64) throws -> Int64 {
        guard base >= 0, basisPoints >= 0 else {
            throw FinancialError.negativeAmount
        }
        let (product, overflow) = base.multipliedReportingOverflow(by: basisPoints)
        guard !overflow else {
            throw FinancialError.arithmeticOverflow
        }

        let quotient = product / fullRate
        let remainder = product % fullRate
        return quotient + (remainder * 2 >= fullRate ? 1 : 0)
    }

    static func includedAmounts(
        gross: Int64,
        components: [IncludedRateComponent]
    ) throws -> [UUID: Int64] {
        guard gross >= 0 else {
            throw FinancialError.negativeAmount
        }
        guard components.allSatisfy({ $0.basisPoints >= 0 }) else {
            throw FinancialError.negativeWeight
        }

        let baseID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
        let recipients = [
            MoneyAllocationRecipient(id: baseID, position: -1, weight: fullRate)
        ] + components.map {
            MoneyAllocationRecipient(id: $0.id, position: $0.position, weight: $0.basisPoints)
        }
        var allocation = try MoneyAllocator.proportional(total: gross, recipients: recipients)
        allocation.removeValue(forKey: baseID)
        return allocation
    }
}

