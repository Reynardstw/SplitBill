import Fluent

struct AddSettlementAdjustmentLifecycle: AsyncMigration {
    func prepare(on database: any Database) async throws {
        try await database.schema(SettlementAdjustment.schema)
            .field("transferred_by", .uuid, .references(User.schema, "id", onDelete: .restrict))
            .field("transferred_at", .datetime)
            .field("confirmed_by", .uuid, .references(User.schema, "id", onDelete: .restrict))
            .field("confirmed_at", .datetime)
            .field("updated_at", .datetime)
            .update()
    }

    func revert(on database: any Database) async throws {
        try await database.schema(SettlementAdjustment.schema)
            .deleteField("transferred_by")
            .deleteField("transferred_at")
            .deleteField("confirmed_by")
            .deleteField("confirmed_at")
            .deleteField("updated_at")
            .update()
    }
}
