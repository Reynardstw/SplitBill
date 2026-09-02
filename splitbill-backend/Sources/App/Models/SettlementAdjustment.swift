import Fluent
import Foundation

final class SettlementAdjustment: Model, @unchecked Sendable {
    static let schema = "settlement_adjustments"

    @ID(key: .id) var id: UUID?
    @Parent(key: "expense_id") var expense: Expense
    @OptionalParent(key: "superseded_settlement_id") var supersededSettlement: Settlement?
    @Parent(key: "from_participant_id") var fromParticipant: Participant
    @Parent(key: "to_participant_id") var toParticipant: Participant
    @Field(key: "amount") var amount: Int64
    @Field(key: "status") var status: String
    @Field(key: "financial_version") var financialVersion: Int
    @OptionalParent(key: "transferred_by") var transferredBy: User?
    @OptionalField(key: "transferred_at") var transferredAt: Date?
    @OptionalParent(key: "confirmed_by") var confirmedBy: User?
    @OptionalField(key: "confirmed_at") var confirmedAt: Date?
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?
    @Timestamp(key: "updated_at", on: .update) var updatedAt: Date?

    init() {}
}
