import Vapor

struct CreateGuestReportTokenRequest: Content, Sendable {
    let participantID: UUID
    let expiresInDays: Int?
}

struct GuestReportTokenResponse: Content {
    let id: UUID
    let token: String
    let expiresAt: Date
}

struct GuestReportResponse: Content {
    let expenseID: UUID
    let title: String
    let status: ExpenseStatus
    let declaredTotal: Int64
    let guestParticipantID: UUID
    let guestName: String
    let outgoingAmount: Int64
    let incomingAmount: Int64
    let settlements: [SettlementResponse]
    let adjustments: [SettlementResponse]
}
