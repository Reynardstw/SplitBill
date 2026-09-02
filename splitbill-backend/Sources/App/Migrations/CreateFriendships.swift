import Fluent
import SQLKit

struct CreateFriendships: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(Friendship.schema)
            .id()
            .field("requester_id", .uuid, .required, .references(User.schema, "id", onDelete: .cascade))
            .field("addressee_id", .uuid, .required, .references(User.schema, "id", onDelete: .cascade))
            .field("pair_key", .string, .required)
            .field("status", .string, .required)
            .field("created_at", .datetime)
            .field("updated_at", .datetime)
            .unique(on: "pair_key")
            .create()

        if let sql = database as? any SQLDatabase {
            try await sql.raw("ALTER TABLE friendships ADD CONSTRAINT friendships_distinct_users CHECK (requester_id <> addressee_id)").run()
            try await sql.raw("ALTER TABLE friendships ADD CONSTRAINT friendships_status_check CHECK (status IN ('pending', 'accepted', 'rejected', 'blocked'))").run()
            try await sql.raw("CREATE INDEX friendships_requester_status_idx ON friendships (requester_id, status)").run()
            try await sql.raw("CREATE INDEX friendships_addressee_status_idx ON friendships (addressee_id, status)").run()
        }
    }

    func revert(on database: any Database) async throws {
        try await database.schema(Friendship.schema).delete()
    }
}
