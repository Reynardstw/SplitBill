import Fluent
import SQLKit

struct CreateGuestReportTokens: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(GuestReportToken.schema)
            .id()
            .field("expense_id", .uuid, .required, .references(Expense.schema, "id", onDelete: .cascade))
            .field("participant_id", .uuid, .required, .references(Participant.schema, "id", onDelete: .restrict))
            .field("token_hash", .string, .required)
            .field("expires_at", .datetime, .required)
            .field("revoked_at", .datetime)
            .field("created_by", .uuid, .required, .references(User.schema, "id", onDelete: .restrict))
            .field("created_at", .datetime)
            .unique(on: "token_hash")
            .create()

        if let sql = database as? any SQLDatabase {
            try await sql.raw("CREATE INDEX guest_report_tokens_expense_participant_idx ON guest_report_tokens (expense_id, participant_id)").run()
            try await sql.raw("CREATE INDEX guest_report_tokens_expiry_idx ON guest_report_tokens (expires_at)").run()
        }
    }

    func revert(on database: any Database) async throws {
        try await database.schema(GuestReportToken.schema).delete()
    }
}
