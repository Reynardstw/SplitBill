import Fluent
import Foundation

final class BillGroup: Model, @unchecked Sendable {
    static let schema = "groups"

    @ID(key: .id) var id: UUID?
    @Field(key: "name") var name: String
    @Parent(key: "created_by") var creator: User
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?
    @Timestamp(key: "updated_at", on: .update) var updatedAt: Date?

    init() {}

    init(name: String, createdBy: UUID) {
        self.name = name
        self.$creator.id = createdBy
    }
}
