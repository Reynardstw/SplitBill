import Fluent
import SQLKit

struct AddExpenseEditLogActorKind: AsyncMigration {
    func prepare(on database: any Database) async throws {
        guard let sql = database as? any SQLDatabase else { return }
        try await sql.raw("ALTER TABLE expense_edit_log ALTER COLUMN actor_id DROP NOT NULL").run()
        try await sql.raw("ALTER TABLE expense_edit_log ADD COLUMN actor_kind TEXT NOT NULL DEFAULT 'user'").run()
        try await sql.raw("ALTER TABLE expense_edit_log ADD CONSTRAINT expense_edit_log_actor_kind_check CHECK (actor_kind IN ('user', 'system'))").run()
        try await sql.raw("ALTER TABLE expense_edit_log ADD CONSTRAINT expense_edit_log_actor_check CHECK ((actor_kind = 'system' AND actor_id IS NULL) OR (actor_kind = 'user' AND actor_id IS NOT NULL))").run()
    }

    func revert(on database: any Database) async throws {
        guard let sql = database as? any SQLDatabase else { return }
        try await sql.raw("DELETE FROM expense_edit_log WHERE actor_id IS NULL").run()
        try await sql.raw("ALTER TABLE expense_edit_log DROP CONSTRAINT expense_edit_log_actor_check").run()
        try await sql.raw("ALTER TABLE expense_edit_log DROP CONSTRAINT expense_edit_log_actor_kind_check").run()
        try await sql.raw("ALTER TABLE expense_edit_log DROP COLUMN actor_kind").run()
        try await sql.raw("ALTER TABLE expense_edit_log ALTER COLUMN actor_id SET NOT NULL").run()
    }
}
