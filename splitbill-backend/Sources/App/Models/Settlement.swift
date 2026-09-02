import Fluent
import Foundation

final class Settlement: Model, @unchecked Sendable {
    static let schema = "settlements"

    @ID(key: .id) var id: UUID?
    @Parent(key: "expense_id") var expense: Expense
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

    init(expenseID: UUID, from: UUID, to: UUID, amount: Int64, financialVersion: Int) {
        self.$expense.id = expenseID
        self.$fromParticipant.id = from
        self.$toParticipant.id = to
        self.amount = amount
        self.status = SettlementStatus.pending.rawValue
        self.financialVersion = financialVersion
    }
}
