import Vapor

struct CreateExpenseRequest: Content, Sendable {
    let title: String
    let paidByParticipantID: UUID
    let participantIDs: [UUID]?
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

/// Body buat `POST expenses/:expenseID/participants/:participantID/respond`
/// -- satu keputusan untuk SELURUH item yang sudah di-assign ke participant
/// itu sekaligus (bukan per-item), sesuai flow "pembuat bill assign semua di
/// awal, participant lain tinggal Accept/Reject satu kali".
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
    let groupID: UUID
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
    /// Non-nil kalau participant ini menekan "Reject" pada ringkasan
    /// assignment miliknya. Assignment (ItemClaim) TIDAK dihapus -- dipakai
    /// klien buat nampilkan badge merah di layar pembuat bill supaya dia
    /// tahu perlu re-assign manual orang ini.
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
