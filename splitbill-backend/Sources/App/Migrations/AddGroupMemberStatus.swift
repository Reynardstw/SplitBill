import Fluent
import SQLKit

struct AddGroupMemberStatus: AsyncMigration {
    func prepare(on database: any Database) async throws {
        guard let sql = database as? any SQLDatabase else { return }
        try await sql.raw("ALTER TABLE group_members ADD COLUMN status TEXT NOT NULL DEFAULT 'accepted'").run()
        try await sql.raw("ALTER TABLE group_members ADD CONSTRAINT group_members_status_check CHECK (status IN ('pending', 'accepted'))").run()
        try await sql.raw("CREATE INDEX group_members_participant_status_idx ON group_members (participant_id, status)").run()
    }

    func revert(on database: any Database) async throws {
        guard let sql = database as? any SQLDatabase else { return }
        try await sql.raw("DROP INDEX IF EXISTS group_members_participant_status_idx").run()
        try await sql.raw("ALTER TABLE group_members DROP CONSTRAINT IF EXISTS group_members_status_check").run()
        try await sql.raw("ALTER TABLE group_members DROP COLUMN status").run()
    }
}
