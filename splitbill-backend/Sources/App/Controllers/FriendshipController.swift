import Fluent
import Vapor

struct FriendshipController: RouteCollection, Sendable {
    private let service = FriendshipService()

    func boot(routes: any RoutesBuilder) throws {
        let friends = routes.grouped("friends")
        friends.post("requests", use: sendRequest)
        friends.get(use: list)
        friends.post(":friendshipID", "accept", use: accept)
        friends.post(":friendshipID", "reject", use: reject)
        friends.post(":friendshipID", "block", use: block)
        friends.delete(":friendshipID", use: remove)
    }

    private func sendRequest(request: Request) async throws -> FriendshipResponse {
        let input = try request.content.decode(CreateFriendRequest.self)
        let userID = try request.auth.require(User.self).requireID()
        let friendship = try await service.sendRequest(from: userID, toEmail: input.email, on: request.db)
        try await friendship.$requester.load(on: request.db)
        try await friendship.$addressee.load(on: request.db)
        return try .init(friendship: friendship, currentUserID: userID)
    }

    private func list(request: Request) async throws -> Page<FriendshipResponse> {
        let userID = try request.auth.require(User.self).requireID()
        let pageRequest = try request.query.decode(PageRequest.self)
        let status = request.query[String.self, at: "status"].flatMap(FriendshipStatus.init(rawValue:))
        let page = try await service.list(for: userID, status: status, pageRequest: pageRequest, on: request.db)
        return try page.map { try .init(friendship: $0, currentUserID: userID) }
    }

    private func accept(request: Request) async throws -> FriendshipResponse {
        try await transition(request: request, to: .accepted)
    }

    private func reject(request: Request) async throws -> FriendshipResponse {
        try await transition(request: request, to: .rejected)
    }

    private func block(request: Request) async throws -> FriendshipResponse {
        try await transition(request: request, to: .blocked)
    }

    /// Unfriend permanen — hapus row friendship-nya (bukan block). Beda dari
    /// `block`: kedua pihak bisa saling kirim friend request lagi nanti.
    private func remove(request: Request) async throws -> HTTPStatus {
        let friendshipID = try request.parameters.require("friendshipID", as: UUID.self)
        let userID = try request.auth.require(User.self).requireID()
        try await service.remove(friendshipID: friendshipID, actorID: userID, on: request.db)
        return .noContent
    }

    private func transition(request: Request, to status: FriendshipStatus) async throws -> FriendshipResponse {
        let friendshipID = try request.parameters.require("friendshipID", as: UUID.self)
        let userID = try request.auth.require(User.self).requireID()
        let friendship = try await service.transition(friendshipID: friendshipID, actorID: userID, to: status, on: request.db)
        try await friendship.$requester.load(on: request.db)
        try await friendship.$addressee.load(on: request.db)
        return try .init(friendship: friendship, currentUserID: userID)
    }
}
