import Fluent
import Vapor

struct CreateFriendRequest: Content {
    let email: String
}

struct FriendshipResponse: Content {
    let id: UUID
    let status: FriendshipStatus
    let direction: String
    let user: UserResponse
    let createdAt: Date?

    init(friendship: Friendship, currentUserID: UUID) throws {
        let isOutgoing = friendship.$requester.id == currentUserID
        self.id = try friendship.requireID()
        self.status = FriendshipStatus(rawValue: friendship.status) ?? .pending
        self.direction = isOutgoing ? "outgoing" : "incoming"
        self.user = try .init(user: isOutgoing ? friendship.addressee : friendship.requester)
        self.createdAt = friendship.createdAt
    }
}
