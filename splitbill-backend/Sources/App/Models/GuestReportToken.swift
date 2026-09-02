import Fluent
import Foundation

final class GuestReportToken: Model, @unchecked Sendable {
    static let schema = "guest_report_tokens"

    @ID(key: .id) var id: UUID?
    @Parent(key: "expense_id") var expense: Expense
    @Parent(key: "participant_id") var participant: Participant
    @Field(key: "token_hash") var tokenHash: String
    @Field(key: "expires_at") var expiresAt: Date
    @OptionalField(key: "revoked_at") var revokedAt: Date?
    @Parent(key: "created_by") var creator: User
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}
}
