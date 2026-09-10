import Fluent
import Foundation
import Vapor

struct FriendshipService: Sendable {
    func sendRequest(from requesterID: UUID, toEmail rawEmail: String, on database: any Database) async throws -> Friendship {
        let email = rawEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let addressee = try await User.query(on: database).filter(\.$email == email).first() else {
            throw APIError(status: .notFound, code: "user_not_found", message: "User not found.")
        }
        let addresseeID = try addressee.requireID()
        guard requesterID != addresseeID else {
            throw APIError(status: .badRequest, code: "cannot_friend_self", message: "You cannot add yourself.")
        }

        let key = pairKey(requesterID, addresseeID)
        if let existing = try await Friendship.query(on: database).filter(\.$pairKey == key).first() {
            switch FriendshipStatus(rawValue: existing.status) {
            case .rejected:
                existing.$requester.id = requesterID
                existing.$addressee.id = addresseeID
                existing.status = FriendshipStatus.pending.rawValue
                try await existing.update(on: database)
                return existing
            case .blocked:
                throw APIError(status: .forbidden, code: "friendship_blocked", message: "This friendship is blocked.")
            case .pending, .accepted, .none:
                throw APIError(status: .conflict, code: "friendship_exists", message: "A friendship or request already exists.")
            }
        }

        let friendship = Friendship(requesterID: requesterID, addresseeID: addresseeID, pairKey: key)
        do {
            try await friendship.save(on: database)
            return friendship
        } catch let error as any DatabaseError where error.isConstraintFailure {
            throw APIError(status: .conflict, code: "friendship_exists", message: "A friendship or request already exists.")
        }
    }

    func transition(
        friendshipID: UUID,
        actorID: UUID,
        to target: FriendshipStatus,
        on database: any Database
    ) async throws -> Friendship {
        guard let friendship = try await Friendship.find(friendshipID, on: database) else {
            throw APIError(status: .notFound, code: "friendship_not_found", message: "Friendship not found.")
        }
        let current = FriendshipStatus(rawValue: friendship.status)

        switch target {
        case .accepted, .rejected:
            guard friendship.$addressee.id == actorID, current == .pending else {
                throw APIError(status: .conflict, code: "invalid_friendship_transition", message: "Friendship status cannot be changed that way.")
            }
        case .blocked:
            guard friendship.$requester.id == actorID || friendship.$addressee.id == actorID else {
                throw APIError.unauthorized
            }
        case .pending:
            throw APIError(status: .badRequest, code: "invalid_friendship_transition", message: "Use the request endpoint to create a new request.")
        }

        friendship.status = target.rawValue
        try await friendship.update(on: database)
        return friendship
    }

    func remove(friendshipID: UUID, actorID: UUID, on database: any Database) async throws {
        guard let friendship = try await Friendship.find(friendshipID, on: database) else {
            throw APIError(status: .notFound, code: "friendship_not_found", message: "Friendship not found.")
        }
        guard friendship.$requester.id == actorID || friendship.$addressee.id == actorID else {
            throw APIError.unauthorized
        }
        try await friendship.delete(on: database)
    }

    func list(for userID: UUID, status: FriendshipStatus?, pageRequest: PageRequest, on database: any Database) async throws -> Page<Friendship> {
        let query = Friendship.query(on: database)
            .group(.or) {
                $0.filter(\.$requester.$id == userID)
                $0.filter(\.$addressee.$id == userID)
            }
            .with(\.$requester)
            .with(\.$addressee)
            .sort(\.$createdAt, .descending)
        if let status {
            query.filter(\.$status == status.rawValue)
        }
        return try await query.paginate(pageRequest)
    }

    func areFriends(_ first: UUID, _ second: UUID, on database: any Database) async throws -> Bool {
        try await Friendship.query(on: database)
            .filter(\.$pairKey == pairKey(first, second))
            .filter(\.$status == FriendshipStatus.accepted.rawValue)
            .first() != nil
    }

    func pairKey(_ first: UUID, _ second: UUID) -> String {
        [first.uuidString.lowercased(), second.uuidString.lowercased()].sorted().joined(separator: ":")
    }
}
