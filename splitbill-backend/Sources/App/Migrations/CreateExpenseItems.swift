import Fluent
import SQLKit

struct CreateExpenseItems: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(ExpenseItem.schema)
            .id()
            .field("expense_id", .uuid, .required, .references(Expense.schema, "id", onDelete: .cascade))
            .field("name", .string, .required)
            .field("quantity", .int, .required)
            .field("total_price", .int64, .required)
            .field("position", .int, .required)
            .field("created_at", .datetime)
            .field("updated_at", .datetime)
            .unique(on: "expense_id", "position")
            .create()

        if let sql = database as? any SQLDatabase {
            try await sql.raw("ALTER TABLE expense_items ADD CONSTRAINT expense_items_values_check CHECK (quantity > 0 AND total_price >= 0 AND position >= 0)").run()
            try await sql.raw("CREATE INDEX expense_items_expense_idx ON expense_items (expense_id)").run()
        }
    }

    func revert(on database: any Database) async throws {
        try await database.schema(ExpenseItem.schema).delete()
    }
}
