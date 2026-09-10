import Fluent
import Vapor
import VaporToOpenAPI

struct GroupController: RouteCollection, Sendable {
    private let service = GroupService()

    func boot(routes: any RoutesBuilder) throws {
        let groups = routes.grouped("groups")

        groups.post(use: create)
            .openAPI(
                summary: "Buat grup baru",
                body: .type(CreateGroupRequest.self),
                response: .type(GroupDetailResponse.self),
                auth: .bearer()
            )

        groups.get(use: list)
            .openAPI(
                summary: "Daftar grup",
                description: "List semua grup yang diikuti user yang sedang login.",
                response: .type(Page<GroupSummaryResponse>.self),
                auth: .bearer()
            )

        groups.get(":groupID", use: detail)
            .openAPI(
                summary: "Detail grup",
                response: .type(GroupDetailResponse.self),
                auth: .bearer()
            )

        groups.post(":groupID", "members", use: addMember)
            .openAPI(
                summary: "Tambah member akun ke grup",
                description: "Menambahkan user lain (yang sudah punya akun) lewat email ke grup.",
                body: .type(AddGroupMemberRequest.self),
                response: .type(GroupParticipantResponse.self),
                auth: .bearer()
            )

        groups.post(":groupID", "guests", use: addGuest)
            .openAPI(
                summary: "Tambah guest ke grup",
                description: "Menambahkan peserta tanpa akun (guest), cuma nama, ke grup.",
                body: .type(AddGuestRequest.self),
                response: .type(GroupParticipantResponse.self),
                auth: .bearer()
            )

        groups.delete(":groupID", "members", "me", use: leave)
            .openAPI(
                summary: "Keluar dari grup",
                description: "Kalau yang keluar adalah creator, seluruh grup ikut terhapus (belum ada transfer ownership).",
                statusCode: .noContent,
                auth: .bearer()
            )

        groups.delete(":groupID", "members", ":membershipID", use: removeMember)
            .openAPI(
                summary: "Hapus anggota grup",
                description: "Admin (creator) menghapus membership, baik yang masih pending maupun yang sudah accepted.",
                statusCode: .noContent,
                auth: .bearer()
            )

        groups.get("invitations", use: listInvitations)
            .openAPI(
                summary: "Daftar undangan grup pending",
                description: "List undangan grup yang belum direspon user yang sedang login.",
                response: .type(Page<GroupInvitationResponse>.self),
                auth: .bearer()
            )

        groups.post("invitations", ":membershipID", "accept", use: acceptInvitation)
            .openAPI(
                summary: "Terima undangan grup",
                response: .type(GroupDetailResponse.self),
                auth: .bearer()
            )

        groups.post("invitations", ":membershipID", "reject", use: rejectInvitation)
            .openAPI(
                summary: "Tolak undangan grup",
                statusCode: .noContent,
                auth: .bearer()
            )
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

    private func leave(request: Request) async throws -> HTTPStatus {
        let groupID = try request.parameters.require("groupID", as: UUID.self)
        let userID = try request.auth.require(User.self).requireID()
        try await service.leave(groupID: groupID, actorID: userID, on: request.db)
        return .noContent
    }

    private func removeMember(request: Request) async throws -> HTTPStatus {
        let groupID = try request.parameters.require("groupID", as: UUID.self)
        let membershipID = try request.parameters.require("membershipID", as: UUID.self)
        let userID = try request.auth.require(User.self).requireID()
        try await service.removeMember(groupID: groupID, membershipID: membershipID, actorID: userID, on: request.db)
        return .noContent
    }

    private func listInvitations(request: Request) async throws -> Page<GroupInvitationResponse> {
        let userID = try request.auth.require(User.self).requireID()
        let pageRequest = try request.query.decode(PageRequest.self)
        return try await service.pendingInvitations(userID: userID, pageRequest: pageRequest, on: request.db)
            .map { try .init(membership: $0) }
    }

    private func acceptInvitation(request: Request) async throws -> GroupDetailResponse {
        let membershipID = try request.parameters.require("membershipID", as: UUID.self)
        let userID = try request.auth.require(User.self).requireID()
        guard let membership = try await service.respondToInvite(membershipID: membershipID, actorID: userID, accept: true, on: request.db) else {
            throw APIError(status: .notFound, code: "invitation_not_found", message: "Undangan grup tidak ditemukan.")
        }
        let groupID = membership.$group.id
        let result = try await service.detail(groupID: groupID, actorID: userID, on: request.db)
        return try .init(group: result.0, members: result.1.map { try .init(member: $0) })
    }

    private func rejectInvitation(request: Request) async throws -> HTTPStatus {
        let membershipID = try request.parameters.require("membershipID", as: UUID.self)
        let userID = try request.auth.require(User.self).requireID()
        _ = try await service.respondToInvite(membershipID: membershipID, actorID: userID, accept: false, on: request.db)
        return .noContent
    }
}
