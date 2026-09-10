import Fluent
import Foundation

final class Expense: Model, @unchecked Sendable {
    static let schema = "expenses"

    @ID(key: .id) var id: UUID?
    @OptionalParent(key: "group_id") var group: BillGroup?
    @Parent(key: "paid_by_participant_id") var paidBy: Participant
    @Parent(key: "created_by") var creator: User
    @Field(key: "title") var title: String
    @Field(key: "status") var status: String
    @Field(key: "edit_locked") var editLocked: Bool
    @Field(key: "declared_total") var declaredTotal: Int64
    @Field(key: "discount_mode") var discountMode: String
    @Field(key: "discount_input_kind") var discountInputKind: String
    @Field(key: "discount_input_value") var discountInputValue: Int64
    @Field(key: "discount_amount") var discountAmount: Int64
    @Field(key: "tax_input_kind") var taxInputKind: String
    @Field(key: "tax_input_value") var taxInputValue: Int64
    @Field(key: "tax_amount") var taxAmount: Int64
    @Field(key: "tax_included") var taxIncluded: Bool
    @Field(key: "service_input_kind") var serviceInputKind: String
    @Field(key: "service_input_value") var serviceInputValue: Int64
    @Field(key: "service_amount") var serviceAmount: Int64
    @Field(key: "service_included") var serviceIncluded: Bool
    @Field(key: "occurred_at") var occurredAt: Date
    @Field(key: "claim_timeout_at") var claimTimeoutAt: Date
    @OptionalField(key: "finalized_at") var finalizedAt: Date?
    @Field(key: "financial_version") var financialVersion: Int
    @OptionalField(key: "idempotency_key") var idempotencyKey: String?
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?
    @Timestamp(key: "updated_at", on: .update) var updatedAt: Date?

    init() {}
}
