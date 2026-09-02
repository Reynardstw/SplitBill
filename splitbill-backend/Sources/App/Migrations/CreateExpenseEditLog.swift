import Fluent
import SQLKit

struct CreateExpenseEditLog: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(ExpenseEditLog.schema)
            .id()
            .field("expense_id", .uuid, .required, .references(Expense.schema, "id", onDelete: .restrict))
            .field("actor_id", .uuid, .required, .references(User.schema, "id", onDelete: .restrict))
            .field("field", .string, .required)
            .field("old_value", .string)
            .field("new_value", .string)
            .field("financial_version", .int, .required)
            .field("created_at", .datetime)
            .create()

        if let sql = database as? any SQLDatabase {
            try await sql.raw("ALTER TABLE expense_edit_log ADD CONSTRAINT expense_edit_log_version_check CHECK (financial_version > 0)").run()
            try await sql.raw("CREATE INDEX expense_edit_log_expense_created_idx ON expense_edit_log (expense_id, created_at)").run()
        }
    }

    func revert(on database: any Database) async throws {
        try await database.schema(ExpenseEditLog.schema).delete()
    }
}
