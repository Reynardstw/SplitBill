import Fluent
import Foundation

final class ExpenseDiscountAllocation: Model, @unchecked Sendable {
    static let schema = "expense_discount_allocations"

    @ID(key: .id) var id: UUID?
    @Parent(key: "expense_id") var expense: Expense
    @OptionalParent(key: "participant_id") var participant: Participant?
    @OptionalParent(key: "item_id") var item: ExpenseItem?
    @Field(key: "amount") var amount: Int64
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}
}
