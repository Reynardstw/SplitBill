import Fluent
import Vapor

struct GroupController: RouteCollection, Sendable {
    private let service = GroupService()

    func boot(routes: any RoutesBuilder) throws {
        let groups = routes.grouped("groups")
        groups.post(use: create)
        groups.get(use: list)
        groups.get(":groupID", use: detail)
        groups.post(":groupID", "members", use: addMember)
        groups.post(":groupID", "guests", use: addGuest)
        groups.delete(":groupID", "members", "me", use: leave)
    }

    private func create(request: Request) async throws -> GroupDetailResponse {
        let input = try request.content.decode(CreateGroupRequest.self)
        let userID = try request.auth.require(User.self).requireID()
        let group = try await service.create(name: input.name, creatorID: userID, on: request.db)
        let result = try await service.detail(groupID: group.requireID(), actorID: userID, on: request.db)
        return try .init(group: result.0, members: result.1.map { try .init(member: $0) })
    }

    private func list(request: Request) async throws -> Page<GroupSummaryResponse> {
        let userID = try request.auth.require(User.self).requireID()
        let pageRequest = try request.query.decode(PageRequest.self)
        return try await service.list(userID: userID, pageRequest: pageRequest, on: request.db)
            .map { try .init(membership: $0) }
    }

    private func detail(request: Request) async throws -> GroupDetailResponse {
        let groupID = try request.parameters.require("groupID", as: UUID.self)
        let userID = try request.auth.require(User.self).requireID()
        let result = try await service.detail(groupID: groupID, actorID: userID, on: request.db)
        return try .init(group: result.0, members: result.1.map { try .init(member: $0) })
    }

    private func addMember(request: Request) async throws -> GroupParticipantResponse {
        let groupID = try request.parameters.require("groupID", as: UUID.self)
        let userID = try request.auth.require(User.self).requireID()
        let input = try request.content.decode(AddGroupMemberRequest.self)
        let member = try await service.addAccountMember(groupID: groupID, email: input.email, actorID: userID, on: request.db)
        try await member.$participant.load(on: request.db)
        try await member.participant.$user.load(on: request.db)
        return try .init(member: member)
    }

    private func addGuest(request: Request) async throws -> GroupParticipantResponse {
        let groupID = try request.parameters.require("groupID", as: UUID.self)
        let userID = try request.auth.require(User.self).requireID()
        let input = try request.content.decode(AddGuestRequest.self)
        let member = try await service.addGuest(groupID: groupID, name: input.name, actorID: userID, on: request.db)
        try await member.$participant.load(on: request.db)
        return try .init(member: member)
    }

    /// Keluar dari grup. Kalau yang keluar adalah creator, seluruh grup ikut
    /// terhapus (lihat `GroupService.leave` — belum ada transfer ownership).
    private func leave(request: Request) async throws -> HTTPStatus {
        let groupID = try request.parameters.require("groupID", as: UUID.self)
        let userID = try request.auth.require(User.self).requireID()
        try await service.leave(groupID: groupID, actorID: userID, on: request.db)
        return .noContent
    }
}
