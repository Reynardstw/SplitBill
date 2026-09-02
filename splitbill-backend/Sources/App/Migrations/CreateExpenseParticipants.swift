import Fluent
import SQLKit

struct CreateExpenseParticipants: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(ExpenseParticipant.schema)
            .id()
            .field("expense_id", .uuid, .required, .references(Expense.schema, "id", onDelete: .cascade))
            .field("participant_id", .uuid, .required, .references(Participant.schema, "id", onDelete: .restrict))
            .field("position", .int, .required)
            .field("has_acted", .bool, .required)
            .field("acted_at", .datetime)
            .field("created_at", .datetime)
            .unique(on: "expense_id", "participant_id")
            .unique(on: "expense_id", "position")
            .create()

        if let sql = database as? any SQLDatabase {
            try await sql.raw("ALTER TABLE expense_participants ADD CONSTRAINT expense_participants_position_check CHECK (position >= 0)").run()
            try await sql.raw("CREATE INDEX expense_participants_participant_idx ON expense_participants (participant_id, expense_id)").run()
        }
    }

    func revert(on database: any Database) async throws {
        try await database.schema(ExpenseParticipant.schema).delete()
    }
}
