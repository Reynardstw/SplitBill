import Fluent
import Foundation

final class ExpenseItem: Model, @unchecked Sendable {
    static let schema = "expense_items"

    @ID(key: .id) var id: UUID?
    @Parent(key: "expense_id") var expense: Expense
    @Field(key: "name") var name: String
    @Field(key: "quantity") var quantity: Int
    @Field(key: "total_price") var totalPrice: Int64
    @Field(key: "position") var position: Int
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?
    @Timestamp(key: "updated_at", on: .update) var updatedAt: Date?

    init() {}

    init(expenseID: UUID, name: String, quantity: Int, totalPrice: Int64, position: Int) {
        self.$expense.id = expenseID
        self.name = name
        self.quantity = quantity
        self.totalPrice = totalPrice
        self.position = position
    }
}
