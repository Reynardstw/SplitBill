import Fluent
import SQLKit

struct CreateExpenses: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(Expense.schema)
            .id()
            .field("group_id", .uuid, .required, .references(BillGroup.schema, "id", onDelete: .cascade))
            .field("paid_by_participant_id", .uuid, .required, .references(Participant.schema, "id", onDelete: .restrict))
            .field("created_by", .uuid, .required, .references(User.schema, "id", onDelete: .restrict))
            .field("title", .string, .required)
            .field("status", .string, .required)
            .field("edit_locked", .bool, .required)
            .field("declared_total", .int64, .required)
            .field("discount_mode", .string, .required)
            .field("discount_input_kind", .string, .required)
            .field("discount_input_value", .int64, .required)
            .field("discount_amount", .int64, .required)
            .field("tax_input_kind", .string, .required)
            .field("tax_input_value", .int64, .required)
            .field("tax_amount", .int64, .required)
            .field("tax_included", .bool, .required)
            .field("service_input_kind", .string, .required)
            .field("service_input_value", .int64, .required)
            .field("service_amount", .int64, .required)
            .field("service_included", .bool, .required)
            .field("occurred_at", .datetime, .required)
            .field("claim_timeout_at", .datetime, .required)
            .field("finalized_at", .datetime)
            .field("financial_version", .int, .required)
            .field("idempotency_key", .string)
            .field("created_at", .datetime)
            .field("updated_at", .datetime)
            .unique(on: "created_by", "idempotency_key")
            .create()

        if let sql = database as? any SQLDatabase {
            try await sql.raw("ALTER TABLE expenses ADD CONSTRAINT expenses_status_check CHECK (status IN ('pending_claims', 'final'))").run()
            try await sql.raw("ALTER TABLE expenses ADD CONSTRAINT expenses_discount_mode_check CHECK (discount_mode IN ('proportional', 'equal', 'item_specific', 'manual'))").run()
            try await sql.raw("ALTER TABLE expenses ADD CONSTRAINT expenses_input_kind_check CHECK (discount_input_kind IN ('nominal', 'percentage') AND tax_input_kind IN ('nominal', 'percentage') AND service_input_kind IN ('nominal', 'percentage'))").run()
            try await sql.raw("ALTER TABLE expenses ADD CONSTRAINT expenses_nonnegative_money CHECK (declared_total >= 0 AND discount_input_value >= 0 AND discount_amount >= 0 AND tax_input_value >= 0 AND tax_amount >= 0 AND service_input_value >= 0 AND service_amount >= 0)").run()
            try await sql.raw("ALTER TABLE expenses ADD CONSTRAINT expenses_financial_version_positive CHECK (financial_version > 0)").run()
            try await sql.raw("CREATE INDEX expenses_group_created_at_idx ON expenses (group_id, created_at DESC)").run()
            try await sql.raw("CREATE INDEX expenses_status_timeout_idx ON expenses (status, claim_timeout_at)").run()
        }
    }

    func revert(on database: any Database) async throws {
        try await database.schema(Expense.schema).delete()
    }
}
