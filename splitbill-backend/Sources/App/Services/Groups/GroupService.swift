import Fluent
import Foundation
import Vapor

struct GroupService: Sendable {
    private let friendships = FriendshipService()

    func create(name rawName: String, creatorID: UUID, on database: any Database) async throws -> BillGroup {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (2...80).contains(name.count) else {
            throw APIError(status: .badRequest, code: "invalid_group_name", message: "Nama grup harus 2–80 karakter.")
        }

        return try await database.transaction { transaction in
            let participant = try await self.accountParticipant(for: creatorID, createdBy: creatorID, on: transaction)
            let group = BillGroup(name: name, createdBy: creatorID)
            try await group.save(on: transaction)
            try await GroupMember(
                groupID: group.requireID(),
                participantID: participant.requireID(),
                role: .admin
            ).save(on: transaction)
            return group
        }
    }

    func addAccountMember(groupID: UUID, email rawEmail: String, actorID: UUID, on database: any Database) async throws -> GroupMember {
        _ = try await requireAdmin(groupID: groupID, actorID: actorID, on: database)
        let email = rawEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let user = try await User.query(on: database).filter(\.$email == email).first() else {
            throw APIError(status: .notFound, code: "user_not_found", message: "User tidak ditemukan.")
        }
        let userID = try user.requireID()
        guard userID != actorID, try await friendships.areFriends(actorID, userID, on: database) else {
            throw APIError(status: .forbidden, code: "friendship_required", message: "User harus menjadi friend sebelum masuk grup.")
        }

        return try await database.transaction { transaction in
            let participant = try await self.accountParticipant(for: userID, createdBy: actorID, on: transaction)
            return try await self.addMembership(groupID: groupID, participantID: participant.requireID(), role: .member, on: transaction)
        }
    }

    func addGuest(groupID: UUID, name rawName: String, actorID: UUID, on database: any Database) async throws -> GroupMember {
        _ = try await requireAdmin(groupID: groupID, actorID: actorID, on: database)
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (1...80).contains(name.count) else {
            throw APIError(status: .badRequest, code: "invalid_guest_name", message: "Nama guest harus 1–80 karakter.")
        }

        return try await database.transaction { transaction in
            let participant = Participant(guestName: name, createdBy: actorID)
            try await participant.save(on: transaction)
            return try await self.addMembership(groupID: groupID, participantID: participant.requireID(), role: .member, on: transaction)
        }
    }

    func list(userID: UUID, pageRequest: PageRequest, on database: any Database) async throws -> Page<GroupMember> {
        guard let participant = try await Participant.query(on: database).filter(\.$user.$id == userID).first() else {
            return .init(items: [], metadata: .init(page: pageRequest.page, per: pageRequest.per, total: 0))
        }
        return try await GroupMember.query(on: database)
            .filter(\.$participant.$id == participant.requireID())
            .with(\.$group)
            .sort(\.$createdAt, .descending)
            .paginate(pageRequest)
    }

    func detail(groupID: UUID, actorID: UUID, on database: any Database) async throws -> (BillGroup, [GroupMember]) {
        guard let participant = try await Participant.query(on: database).filter(\.$user.$id == actorID).first(),
              try await GroupMember.query(on: database)
                .filter(\.$group.$id == groupID)
                .filter(\.$participant.$id == participant.requireID())
                .first() != nil,
              let group = try await BillGroup.find(groupID, on: database)
        else {
            throw APIError(status: .notFound, code: "group_not_found", message: "Grup tidak ditemukan.")
        }

        let members = try await GroupMember.query(on: database)
            .filter(\.$group.$id == groupID)
            .with(\.$participant) { participant in
                participant.with(\.$user)
            }
            .sort(\.$createdAt, .ascending)
            .all()
        return (group, members)
    }

    /// Keluar dari grup. Kalau `actorID` adalah creator grup, seluruh grup
    /// (beserta semua `GroupMember`-nya) dihapus — belum ada fitur transfer
    /// ownership, jadi creator tidak bisa "cuma leave" sementara member lain
    /// tetap punya grup itu. Member biasa (bukan creator) yang leave hanya
    /// menghapus `GroupMember` miliknya sendiri, grup tetap ada untuk yang lain.
    func leave(groupID: UUID, actorID: UUID, on database: any Database) async throws {
        guard let group = try await BillGroup.find(groupID, on: database) else {
            throw APIError(status: .notFound, code: "group_not_found", message: "Grup tidak ditemukan.")
        }
        guard let participant = try await Participant.query(on: database).filter(\.$user.$id == actorID).first(),
              let membership = try await GroupMember.query(on: database)
                .filter(\.$group.$id == groupID)
                .filter(\.$participant.$id == participant.requireID())
                .first()
        else {
            throw APIError(status: .notFound, code: "group_member_not_found", message: "Kamu bukan anggota grup ini.")
        }

        if group.$creator.id == actorID {
            try await database.transaction { transaction in
                try await GroupMember.query(on: transaction).filter(\.$group.$id == groupID).delete()
                try await group.delete(on: transaction)
            }
        } else {
            try await membership.delete(on: database)
        }
    }

    private func requireAdmin(groupID: UUID, actorID: UUID, on database: any Database) async throws -> BillGroup {
        guard let group = try await BillGroup.find(groupID, on: database), group.$creator.id == actorID else {
            throw APIError(status: .forbidden, code: "group_admin_required", message: "Hanya creator grup yang dapat melakukan aksi ini.")
        }
        return group
    }

    private func accountParticipant(for userID: UUID, createdBy: UUID, on database: any Database) async throws -> Participant {
        if let existing = try await Participant.query(on: database).filter(\.$user.$id == userID).first() {
            return existing
        }
        let participant = Participant(userID: userID, createdBy: createdBy)
        try await participant.save(on: database)
        return participant
    }

    private func addMembership(groupID: UUID, participantID: UUID, role: GroupMemberRole, on database: any Database) async throws -> GroupMember {
        let member = GroupMember(groupID: groupID, participantID: participantID, role: role)
        do {
            try await member.save(on: database)
            return member
        } catch let error as any DatabaseError where error.isConstraintFailure {
            throw APIError(status: .conflict, code: "group_member_exists", message: "Participant sudah menjadi anggota grup.")
        }
    }
}
