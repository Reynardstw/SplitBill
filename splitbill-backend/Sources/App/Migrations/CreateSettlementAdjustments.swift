import Fluent
import SQLKit

struct CreateSettlementAdjustments: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(SettlementAdjustment.schema)
            .id()
            .field("expense_id", .uuid, .required, .references(Expense.schema, "id", onDelete: .cascade))
            .field("superseded_settlement_id", .uuid, .references(Settlement.schema, "id", onDelete: .restrict))
            .field("from_participant_id", .uuid, .required, .references(Participant.schema, "id", onDelete: .restrict))
            .field("to_participant_id", .uuid, .required, .references(Participant.schema, "id", onDelete: .restrict))
            .field("amount", .int64, .required)
            .field("status", .string, .required)
            .field("financial_version", .int, .required)
            .field("created_at", .datetime)
            .unique(
                on: "expense_id", "from_participant_id", "to_participant_id", "financial_version",
                name: "uq_adjustment_route_version"
            )
            .create()

        if let sql = database as? any SQLDatabase {
            try await sql.raw("ALTER TABLE settlement_adjustments ADD CONSTRAINT settlement_adjustments_values_check CHECK (amount > 0 AND financial_version > 0 AND from_participant_id <> to_participant_id)").run()
            try await sql.raw("ALTER TABLE settlement_adjustments ADD CONSTRAINT settlement_adjustments_status_check CHECK (status IN ('pending', 'awaiting_confirmation', 'confirmed'))").run()
            try await sql.raw("CREATE INDEX settlement_adjustments_expense_idx ON settlement_adjustments (expense_id, financial_version)").run()
        }
    }

    func revert(on database: any Database) async throws {
        try await database.schema(SettlementAdjustment.schema).delete()
    }
}
