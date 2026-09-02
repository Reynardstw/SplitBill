import Fluent
import Foundation

final class Participant: Model, @unchecked Sendable {
    static let schema = "participants"

    @ID(key: .id) var id: UUID?
    @OptionalParent(key: "user_id") var user: User?
    @OptionalField(key: "guest_name") var guestName: String?
    @Parent(key: "created_by") var createdBy: User
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(userID: UUID, createdBy: UUID) {
        self.$user.id = userID
        self.$createdBy.id = createdBy
    }

    init(guestName: String, createdBy: UUID) {
        self.guestName = guestName
        self.$createdBy.id = createdBy
    }
}
