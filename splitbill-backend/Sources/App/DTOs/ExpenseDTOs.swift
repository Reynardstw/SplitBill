import Fluent
import Vapor

struct CreateExpenseRequest: Content, Sendable {
    let title: String
    let paidByParticipantID: UUID
    let participantIDs: [UUID]?
    /// Guest baru yang UUID-nya sudah dibuat klien. Row-nya baru lahir saat
    /// expense benar-benar dibuat, supaya draf yang ditinggal tidak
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

struct CreateExpenseItemRequest: Content, Sendable {
    let name: String
    let quantity: Int
    let totalPrice: Int64
}

struct CreateDiscountRequest: Content, Sendable {
    let mode: StoredDiscountMode
    let inputKind: FinancialInputKind
    let value: Int64
    let itemPositions: [Int]?
    let manualAllocations: [ManualDiscountAllocationRequest]?
}

struct ManualDiscountAllocationRequest: Content, Sendable {
    let participantID: UUID
    let amount: Int64
}

struct CreateChargeRequest: Content, Sendable {
    let inputKind: FinancialInputKind
    let value: Int64
    let included: Bool
}

struct ClaimItemRequest: Content, Sendable {
    let participantID: UUID
}

enum AssignmentDecision: String, Content, Sendable {
    case accept
    case reject
}

struct RespondToAssignmentRequest: Content, Sendable {
    let decision: AssignmentDecision
}

struct EditFinalExpenseRequest: Content, Sendable {
    let title: String
    let paidByParticipantID: UUID
    let participantIDs: [UUID]
    let items: [EditFinalExpenseItemRequest]
    let discount: CreateDiscountRequest?
    let tax: CreateChargeRequest?
    let service: CreateChargeRequest?
    let declaredTotal: Int64
    let occurredAt: Date
}

struct EditFinalExpenseItemRequest: Content, Sendable {
    let name: String
    let quantity: Int
    let totalPrice: Int64
    let claimantIDs: [UUID]
}

struct ExpenseMutationResponse: Content {
    let expenseID: UUID
    let status: ExpenseStatus
    let finalizedAt: Date?
}

struct ExpenseSummaryResponse: Content {
    let id: UUID
    let title: String
    let status: ExpenseStatus
    let declaredTotal: Int64
    let occurredAt: Date
    let finalizedAt: Date?
    let financialVersion: Int
}

struct ExpenseDetailResponse: Content {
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
    let participants: [ExpenseParticipantResponse]
    let items: [ExpenseItemResponse]
    let settlements: [SettlementResponse]
    let adjustments: [SettlementResponse]
}

struct ExpenseParticipantResponse: Content {
    let participantID: UUID
    let userID: UUID?
    let displayName: String
    let kind: String
    let position: Int
    let hasActed: Bool

    let rejectedAt: Date?
}

struct ExpenseItemResponse: Content {
    let id: UUID
    let name: String
    let quantity: Int
    let totalPrice: Int64
    let position: Int
    let claimantIDs: [UUID]
}

struct SettlementResponse: Content {
    let id: UUID
    let fromParticipantID: UUID
    let toParticipantID: UUID
    let amount: Int64
    let status: SettlementStatus
    let financialVersion: Int
}


struct NewGuestParticipantRequest: Content, Sendable {
    let id: UUID
    let name: String
}

struct ResolveParticipantsRequest: Content, Sendable {
    let friendEmails: [String]
}

struct ResolvedParticipantResponse: Content, Sendable {
    let participantID: UUID
    let userID: UUID?
    let email: String?
    let displayName: String
    let kind: String

    init(participant: Participant) throws {
        self.participantID = try participant.requireID()
        if let user = participant.user {
            self.userID = try user.requireID()
            self.email = user.email
            self.displayName = user.displayName
            self.kind = "user"
        } else {
            self.userID = nil
            self.email = nil
            self.displayName = participant.guestName ?? "Guest"
            self.kind = "guest"
        }
    }
}
