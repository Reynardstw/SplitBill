import Fluent
import Foundation

final class ExpenseEditLog: Model, @unchecked Sendable {
    static let schema = "expense_edit_log"

    @ID(key: .id) var id: UUID?
    @Parent(key: "expense_id") var expense: Expense
    @OptionalParent(key: "actor_id") var actor: User?
    @Field(key: "actor_kind") var actorKind: String
    @Field(key: "field") var field: String
    @OptionalField(key: "old_value") var oldValue: String?
    @OptionalField(key: "new_value") var newValue: String?
    @Field(key: "financial_version") var financialVersion: Int
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}
}
