import Fluent
import SQLKit

struct CreateExpenseDiscountAllocations: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(ExpenseDiscountAllocation.schema)
            .id()
            .field("expense_id", .uuid, .required, .references(Expense.schema, "id", onDelete: .cascade))
            .field("participant_id", .uuid, .references(Participant.schema, "id", onDelete: .restrict))
            .field("item_id", .uuid, .references(ExpenseItem.schema, "id", onDelete: .cascade))
            .field("amount", .int64, .required)
            .field("created_at", .datetime)
            .unique(on: "expense_id", "participant_id", name: "uq_discount_expense_participant")
            .unique(on: "expense_id", "item_id", name: "uq_discount_expense_item")
            .create()

        if let sql = database as? any SQLDatabase {
            try await sql.raw("ALTER TABLE expense_discount_allocations ADD CONSTRAINT discount_allocations_one_target CHECK ((participant_id IS NOT NULL) <> (item_id IS NOT NULL))").run()
            try await sql.raw("ALTER TABLE expense_discount_allocations ADD CONSTRAINT discount_allocations_amount_check CHECK (amount >= 0)").run()
        }
    }

    func revert(on database: any Database) async throws {
        try await database.schema(ExpenseDiscountAllocation.schema).delete()
    }
}
