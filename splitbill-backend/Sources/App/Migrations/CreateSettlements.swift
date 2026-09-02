import Fluent
import SQLKit

struct CreateSettlements: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(Settlement.schema)
            .id()
            .field("expense_id", .uuid, .required, .references(Expense.schema, "id", onDelete: .cascade))
            .field("from_participant_id", .uuid, .required, .references(Participant.schema, "id", onDelete: .restrict))
            .field("to_participant_id", .uuid, .required, .references(Participant.schema, "id", onDelete: .restrict))
            .field("amount", .int64, .required)
            .field("status", .string, .required)
            .field("financial_version", .int, .required)
            .field("transferred_by", .uuid, .references(User.schema, "id", onDelete: .restrict))
            .field("transferred_at", .datetime)
            .field("confirmed_by", .uuid, .references(User.schema, "id", onDelete: .restrict))
            .field("confirmed_at", .datetime)
            .field("created_at", .datetime)
            .field("updated_at", .datetime)
            .unique(
                on: "expense_id", "from_participant_id", "to_participant_id", "financial_version",
                name: "uq_settlement_route_version"
            )
            .create()

        if let sql = database as? any SQLDatabase {
            try await sql.raw("ALTER TABLE settlements ADD CONSTRAINT settlements_values_check CHECK (amount > 0 AND financial_version > 0 AND from_participant_id <> to_participant_id)").run()
            try await sql.raw("ALTER TABLE settlements ADD CONSTRAINT settlements_status_check CHECK (status IN ('pending', 'awaiting_confirmation', 'confirmed'))").run()
            try await sql.raw("CREATE INDEX settlements_expense_status_idx ON settlements (expense_id, status)").run()
            try await sql.raw("CREATE INDEX settlements_from_status_idx ON settlements (from_participant_id, status)").run()
            try await sql.raw("CREATE INDEX settlements_to_status_idx ON settlements (to_participant_id, status)").run()
        }
    }

    func revert(on database: any Database) async throws {
        try await database.schema(Settlement.schema).delete()
    }
}
