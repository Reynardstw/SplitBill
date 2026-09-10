import Foundation

struct RegisterRequest: Encodable, Sendable {
    let email: String
    let password: String
    let displayName: String
}

struct LoginRequest: Encodable, Sendable {
    let email: String
    let password: String
}

struct RefreshRequest: Encodable, Sendable {
    let refreshToken: String
}

struct CreateGroupRequest: Encodable, Sendable {
    let name: String
}

struct AddGroupMemberRequest: Encodable, Sendable {
    let email: String
}

struct AddGuestRequest: Encodable, Sendable {
    let name: String
}

struct CreateFriendRequest: Encodable, Sendable {
    let email: String
}

struct ClaimItemRequest: Encodable, Sendable {
    let participantID: UUID
}

enum AssignmentDecision: String, Encodable, Sendable {
    case accept
    case reject
}

struct RespondToAssignmentRequest: Encodable, Sendable {
    let decision: AssignmentDecision
}

struct CreateGuestReportTokenRequest: Encodable, Sendable {
    let participantID: UUID
    let expiresInDays: Int?
}

struct CreateExpenseRequest: Encodable, Sendable {
    let title: String
    let paidByParticipantID: UUID
    let participantIDs: [UUID]?
    /// Guest baru yang UUID-nya dibuat di sini. Barisnya baru dibuat server saat
    /// expense benar-benar disimpan, supaya draf yang ditinggal tidak
    /// meninggalkan participant nganggur.
    var guests: [NewGuestParticipantRequest]? = nil
    let items: [CreateExpenseItemRequest]
    let discount: CreateDiscountRequest?
    let tax: CreateChargeRequest?
    let service: CreateChargeRequest?
    let declaredTotal: Int64
    let occurredAt: Date
    let idempotencyKey: String?
}

struct CreateExpenseItemRequest: Encodable, Sendable {
    let name: String
    let quantity: Int
    let totalPrice: Int64
}

struct CreateDiscountRequest: Encodable, Sendable {
    let mode: DiscountMode
    let inputKind: FinancialInputKind
    let value: Int64
    let itemPositions: [Int]?
    let manualAllocations: [ManualDiscountAllocationRequest]?
}

struct ManualDiscountAllocationRequest: Encodable, Sendable {
    let participantID: UUID
    let amount: Int64
}

struct CreateChargeRequest: Encodable, Sendable {
    let inputKind: FinancialInputKind
    let value: Int64
    let included: Bool
}


struct NewGuestParticipantRequest: Encodable, Sendable {
    let id: UUID
    let name: String
}

struct ResolveParticipantsRequest: Encodable, Sendable {
    let friendEmails: [String]
}
