import Fluent
import SQLKit

struct CreateGroupMembers: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(GroupMember.schema)
            .id()
            .field("group_id", .uuid, .required, .references(BillGroup.schema, "id", onDelete: .cascade))
            .field("participant_id", .uuid, .required, .references(Participant.schema, "id", onDelete: .restrict))
            .field("role", .string, .required)
            .field("created_at", .datetime)
            .unique(on: "group_id", "participant_id")
            .create()

        if let sql = database as? any SQLDatabase {
            try await sql.raw("ALTER TABLE group_members ADD CONSTRAINT group_members_role_check CHECK (role IN ('admin', 'member'))").run()
            try await sql.raw("CREATE INDEX group_members_participant_idx ON group_members (participant_id)").run()
        }
    }

    func revert(on database: any Database) async throws {
        try await database.schema(GroupMember.schema).delete()
    }
}
