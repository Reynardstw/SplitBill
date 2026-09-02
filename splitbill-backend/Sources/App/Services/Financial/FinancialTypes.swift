import Foundation

struct FinancialParticipant: Hashable, Sendable {
    let id: UUID
    let position: Int
}

struct FinancialItem: Hashable, Sendable {
    let id: UUID
    let name: String
    let totalPrice: Int64
    let position: Int
    let claimantIDs: [UUID]
}

enum DiscountAllocation: Sendable, Equatable {
    case none
    case proportional(amount: Int64)
    case equal(amount: Int64)
    case itemSpecific(amount: Int64, itemIDs: Set<UUID>)
    case manual(amount: Int64, allocations: [UUID: Int64])

    var amount: Int64 {
        switch self {
        case .none:
            0
        case .proportional(let amount),
             .equal(let amount),
             .itemSpecific(let amount, _),
             .manual(let amount, _):
            amount
        }
    }
}

enum ChargeInclusion: Sendable, Equatable {
    case included
    case excluded
}

struct FinancialCharge: Sendable, Equatable {
    let amount: Int64
    let inclusion: ChargeInclusion

    static let zeroExcluded = FinancialCharge(amount: 0, inclusion: .excluded)
}

struct ExpenseCalculationInput: Sendable {
    let participants: [FinancialParticipant]
    let items: [FinancialItem]
    let discount: DiscountAllocation
    let tax: FinancialCharge
    let service: FinancialCharge
    let declaredTotal: Int64
}

struct ParticipantTotal: Sendable, Equatable {
    let participantID: UUID
    let itemSubtotal: Int64
    let discount: Int64
    let postDiscountBasis: Int64
    let tax: Int64
    let service: Int64
    let total: Int64
}

struct ExpenseCalculationResult: Sendable, Equatable {
    let participantTotals: [ParticipantTotal]
    let itemSubtotal: Int64
    let discount: Int64
    let tax: Int64
    let service: Int64
    let total: Int64
}

struct BalanceEntry: Sendable, Equatable {
    let participantID: UUID
    let amount: Int64
    let position: Int
}

struct SimplifiedDebt: Sendable, Equatable {
    let fromParticipantID: UUID
    let toParticipantID: UUID
    let amount: Int64
}

