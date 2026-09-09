import Fluent
import SQLKit

struct AddExpenseParticipantRejection: AsyncMigration {
    func prepare(on database: any Database) async throws {
        guard let sql = database as? any SQLDatabase else { return }
        try await sql.raw("ALTER TABLE expense_participants ADD COLUMN rejected_at TIMESTAMPTZ").run()
    }

    func revert(on database: any Database) async throws {
        guard let sql = database as? any SQLDatabase else { return }
        try await sql.raw("ALTER TABLE expense_participants DROP COLUMN rejected_at").run()
    }
}
