import Fluent
import SQLKit

struct CreateItemClaims: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(ItemClaim.schema)
            .id()
            .field("item_id", .uuid, .required, .references(ExpenseItem.schema, "id", onDelete: .cascade))
            .field("participant_id", .uuid, .required, .references(Participant.schema, "id", onDelete: .restrict))
            .field("assigned_by", .uuid, .references(User.schema, "id", onDelete: .restrict))
            .field("created_at", .datetime)
            .unique(on: "item_id", "participant_id")
            .create()

        if let sql = database as? any SQLDatabase {
            try await sql.raw("CREATE INDEX item_claims_participant_idx ON item_claims (participant_id)").run()
        }
    }

    func revert(on database: any Database) async throws {
        try await database.schema(ItemClaim.schema).delete()
    }
}
