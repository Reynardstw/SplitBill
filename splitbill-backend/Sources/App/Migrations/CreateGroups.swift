import Fluent
import SQLKit

struct CreateGroups: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(BillGroup.schema)
            .id()
            .field("name", .string, .required)
            .field("created_by", .uuid, .required, .references(User.schema, "id", onDelete: .restrict))
            .field("created_at", .datetime)
            .field("updated_at", .datetime)
            .create()

        if let sql = database as? any SQLDatabase {
            try await sql.raw("CREATE INDEX groups_created_by_idx ON groups (created_by)").run()
        }
    }

    func revert(on database: any Database) async throws {
        try await database.schema(BillGroup.schema).delete()
    }
}
