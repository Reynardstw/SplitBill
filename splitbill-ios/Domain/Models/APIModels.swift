import Foundation

struct User: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    let email: String
    let displayName: String
    let createdAt: Date?
}

struct AuthResponse: Codable, Sendable {
    let user: User
    let accessToken: String
    let accessTokenExpiresAt: Date
    let refreshToken: String
    let refreshTokenExpiresAt: Date
}

struct Page<Item: Codable & Sendable>: Codable, Sendable {
    let items: [Item]
    let metadata: PageMetadata
}

struct PageMetadata: Codable, Sendable {
    let page: Int
    let per: Int
    let total: Int
}

enum GroupMemberRole: String, Codable, Sendable {
    case admin
    case member
}

struct GroupSummary: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    let name: String
    let role: GroupMemberRole
    let createdAt: Date?
}

struct GroupDetail: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    let name: String
    let createdBy: UUID
    let createdAt: Date?
    let members: [GroupParticipant]
}

enum GroupMemberStatus: String, Codable, Sendable {
    case pending
    case accepted
}

struct GroupParticipant: Codable, Hashable, Identifiable, Sendable {
    var id: UUID { participantID }
    /// Nil untuk peserta bill lepas -- mereka tidak punya keanggotaan grup.
    let membershipID: UUID?
    let participantID: UUID
    let role: GroupMemberRole
    let status: GroupMemberStatus
    let kind: String
    let user: User?
    let guestName: String?

    var displayName: String {
        user?.displayName ?? guestName ?? "Participant"
    }
}

struct GroupInvitation: Codable, Hashable, Identifiable, Sendable {
    let membershipID: UUID
    let groupID: UUID
    let groupName: String
    let invitedBy: User
    let createdAt: Date?

    var id: UUID { membershipID }
}

enum FriendshipStatus: String, Codable, Sendable {
    case pending
    case accepted
    case rejected
    case blocked
}

struct Friendship: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    let status: FriendshipStatus
    let direction: String
    let user: User
    let createdAt: Date?
}

enum ExpenseStatus: String, Codable, Sendable {
    case pendingClaims = "pending_claims"
    case final
}

enum DiscountMode: String, Codable, CaseIterable, Sendable {
    case proportional
    case equal
    case itemSpecific = "item_specific"
    case manual
}

enum FinancialInputKind: String, Codable, Sendable {
    case nominal
    case percentage
}

struct ExpenseSummary: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    let title: String
    let status: ExpenseStatus
    let declaredTotal: Int64
    let occurredAt: Date
    let finalizedAt: Date?
    let financialVersion: Int
}

struct ExpenseDetail: Codable, Identifiable, Sendable {
    let id: UUID
    /// Nil untuk bill lepas -- bill yang pesertanya rakitan sendiri, bukan satu grup utuh.
    let groupID: UUID?
    let title: String
    let paidByParticipantID: UUID
    let status: ExpenseStatus
    let declaredTotal: Int64
    let discountAmount: Int64
    let taxAmount: Int64
    let serviceAmount: Int64
    let claimTimeoutAt: Date
    let finalizedAt: Date?
    let financialVersion: Int
    let participants: [ExpenseParticipant]
    let items: [ExpenseItem]
    let settlements: [Settlement]
    let adjustments: [Settlement]
}

struct ExpenseParticipant: Codable, Sendable {
    let participantID: UUID
    let userID: UUID?
    let displayName: String
    let kind: String
    let position: Int
    let hasActed: Bool

    let rejectedAt: Date?
}

struct ExpenseItem: Codable, Identifiable, Sendable {
    let id: UUID
    let name: String
    let quantity: Int
    let totalPrice: Int64
    let position: Int
    let claimantIDs: [UUID]
}

enum SettlementStatus: String, Codable, Sendable {
    case pending
    case awaitingConfirmation = "awaiting_confirmation"
    case confirmed
}

struct Settlement: Codable, Identifiable, Sendable {
    let id: UUID
    let fromParticipantID: UUID
    let toParticipantID: UUID
    let amount: Int64
    let status: SettlementStatus
    let financialVersion: Int
}

struct ExpenseMutationResponse: Codable, Sendable {
    let expenseID: UUID
    let status: ExpenseStatus
    let finalizedAt: Date?
}

struct SettlementActionResponse: Codable, Sendable {
    let id: UUID
    let status: SettlementStatus
    let transferredAt: Date?
    let confirmedAt: Date?
}

struct GuestReportTokenResponse: Codable, Sendable {
    let id: UUID
    let token: String
    let expiresAt: Date
}

struct GuestReportLink: Identifiable, Sendable {
    let id: UUID
    let participantName: String
    let url: URL
    let expiresAt: Date
}

struct RecentBillsSummary: Codable, Sendable {
    let youAreOwedTotal: Int64
    let youOweTotal: Int64
    let bills: [RecentBillSummaryItem]
}

struct RecentBillSummaryItem: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    let groupID: UUID?
    let groupName: String?
    let title: String
    let occurredAt: Date
    let netAmount: Int64
    let isSettled: Bool
    let payerDisplayName: String

    let needsAction: Bool
}


/// Participant hasil terjemahan email teman -- dipakai untuk menyiapkan bill lepas
/// sebelum layar pembuatan bill dibuka.
struct ResolvedParticipant: Codable, Hashable, Identifiable, Sendable {
    let participantID: UUID
    let userID: UUID?
    let email: String?
    let displayName: String
    let kind: String

    var id: UUID { participantID }

    var asGroupParticipant: GroupParticipant {
        GroupParticipant(
            membershipID: nil,
            participantID: participantID,
            role: .member,
            status: .accepted,
            kind: kind,
            user: userID.map { User(id: $0, email: email ?? "", displayName: displayName, createdAt: nil) },
            guestName: userID == nil ? displayName : nil
        )
    }
}
