import Foundation

enum FriendshipStatus: String, Codable, Sendable {
    case pending
    case accepted
    case rejected
    case blocked
}

enum GroupMemberRole: String, Codable, Sendable {
    case admin
    case member
}

enum GroupMemberStatus: String, Codable, Sendable {
    case pending
    case accepted
}

enum ExpenseStatus: String, Codable, Sendable {
    case pendingClaims = "pending_claims"
    case final
}

enum SettlementStatus: String, Codable, Sendable {
    case pending
    case awaitingConfirmation = "awaiting_confirmation"
    case confirmed
}

enum StoredDiscountMode: String, Codable, Sendable {
    case proportional
    case equal
    case itemSpecific = "item_specific"
    case manual
}

enum FinancialInputKind: String, Codable, Sendable {
    case nominal
    case percentage
}
