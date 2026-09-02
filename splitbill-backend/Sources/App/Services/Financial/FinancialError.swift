import Foundation

enum FinancialError: Error, Equatable, Sendable {
    case negativeAmount
    case negativeWeight
    case arithmeticOverflow
    case emptyRecipients
    case zeroTotalWeight
    case duplicateParticipant(UUID)
    case unknownParticipant(UUID)
    case unclaimedItem(UUID)
    case duplicateClaimant(itemID: UUID, participantID: UUID)
    case discountExceedsSubtotal
    case invalidManualDiscount
    case invalidItemSpecificDiscount
    case includedChargesExceedBasis
    case declaredTotalMismatch(expected: Int64, actual: Int64)
    case unbalancedBalances(total: Int64)
}

