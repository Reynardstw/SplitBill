import Fluent
import SQLKit

struct CreateRefreshTokens: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(RefreshToken.schema)
            .id()
            .field("user_id", .uuid, .required, .references(User.schema, "id", onDelete: .cascade))
            .field("token_hash", .string, .required)
            .field("family_id", .uuid, .required)
            .field("replaced_by_id", .uuid)
            .field("revoked_at", .datetime)
            .field("expires_at", .datetime, .required)
            .field("created_at", .datetime)
            .unique(on: "token_hash")
            .create()

        if let sql = database as? any SQLDatabase {
            try await sql.raw("CREATE INDEX refresh_tokens_user_family_idx ON refresh_tokens (user_id, family_id)").run()
            try await sql.raw("CREATE INDEX refresh_tokens_expires_at_idx ON refresh_tokens (expires_at)").run()
        }
    }

    func revert(on database: any Database) async throws {
        try await database.schema(RefreshToken.schema).delete()
    }
}
