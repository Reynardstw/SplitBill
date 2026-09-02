import Fluent
import Foundation

final class Friendship: Model, @unchecked Sendable {
    static let schema = "friendships"

    @ID(key: .id) var id: UUID?
    @Parent(key: "requester_id") var requester: User
    @Parent(key: "addressee_id") var addressee: User
    @Field(key: "pair_key") var pairKey: String
    @Field(key: "status") var status: String
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?
    @Timestamp(key: "updated_at", on: .update) var updatedAt: Date?

    init() {}

    init(requesterID: UUID, addresseeID: UUID, pairKey: String, status: FriendshipStatus = .pending) {
        self.$requester.id = requesterID
        self.$addressee.id = addresseeID
        self.pairKey = pairKey
        self.status = status.rawValue
    }
}
