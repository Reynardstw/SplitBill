import Fluent
import Vapor
import VaporToOpenAPI

struct FriendshipController: RouteCollection, Sendable {
    private let service = FriendshipService()

    func boot(routes: any RoutesBuilder) throws {
        let friends = routes.grouped("friends")

        friends.post("requests", use: sendRequest)
            .openAPI(
                summary: "Kirim friend request",
                description: "Mengirim permintaan pertemanan ke user lain lewat email. Menolak kalau email tidak ditemukan, mengirim ke diri sendiri, atau friendship sudah ada/diblokir.",
                body: .type(CreateFriendRequest.self),
                response: .type(FriendshipResponse.self),
                auth: .bearer()
            )

        friends.get(use: list)
            .openAPI(
                summary: "Daftar friendship",
                description: "List semua friendship milik user yang sedang login, opsional difilter berdasarkan status (pending/accepted/rejected/blocked).",
                response: .type(Page<FriendshipResponse>.self),
                auth: .bearer()
            )

        friends.post(":friendshipID", "accept", use: accept)
            .openAPI(
                summary: "Terima friend request",
                description: "Hanya penerima (addressee) yang boleh accept, dan hanya jika status masih pending.",
                response: .type(FriendshipResponse.self),
                auth: .bearer()
            )

        friends.post(":friendshipID", "reject", use: reject)
            .openAPI(
                summary: "Tolak friend request",
                response: .type(FriendshipResponse.self),
                auth: .bearer()
            )

        friends.post(":friendshipID", "block", use: block)
            .openAPI(
                summary: "Blokir user",
                description: "Kedua pihak (requester maupun addressee) boleh memblokir, di status apapun.",
                response: .type(FriendshipResponse.self),
                auth: .bearer()
            )

        friends.delete(":friendshipID", use: remove)
            .openAPI(
                summary: "Unfriend (hapus permanen)",
                description: "Menghapus baris friendship sepenuhnya -- beda dari block. Kedua pihak bisa saling sendRequest lagi setelah ini.",
                statusCode: .noContent,
                auth: .bearer()
            )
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
