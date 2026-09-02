import Fluent
import SQLKit

struct CreateParticipants: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(Participant.schema)
            .id()
            .field("user_id", .uuid, .references(User.schema, "id", onDelete: .cascade))
            .field("guest_name", .string)
            .field("created_by", .uuid, .required, .references(User.schema, "id", onDelete: .restrict))
            .field("created_at", .datetime)
            .unique(on: "user_id")
            .create()

        if let sql = database as? any SQLDatabase {
            try await sql.raw("ALTER TABLE participants ADD CONSTRAINT participants_exactly_one_identity CHECK ((user_id IS NOT NULL) <> (guest_name IS NOT NULL))").run()
            try await sql.raw("ALTER TABLE participants ADD CONSTRAINT participants_guest_name_not_blank CHECK (guest_name IS NULL OR length(btrim(guest_name)) > 0)").run()
        }
    }

    func revert(on database: any Database) async throws {
        try await database.schema(Participant.schema).delete()
    }
}
