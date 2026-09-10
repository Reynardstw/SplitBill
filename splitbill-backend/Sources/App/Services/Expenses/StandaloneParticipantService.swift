import Fluent
import Foundation
import Vapor

/// Menyiapkan dan memvalidasi participant untuk bill yang tidak menempel pada grup.
///
/// Bill lepas tidak punya `group_members` sebagai sumber kebenaran "siapa boleh
/// ikut", jadi keabsahan tiap participant diperiksa langsung di sini:
/// pemilik akun harus berteman dengan actor, dan guest harus guest buatan actor
/// sendiri.
struct StandaloneParticipantService: Sendable {
    /// Menerjemahkan email teman menjadi participant siap pakai.
    ///
    /// Actor selalu ikut, di urutan pertama, karena bill lepas selalu dibuat
    /// oleh orang yang juga ikut patungan.
    func resolve(friendEmails: [String], actorID: UUID, on database: any Database) async throws -> [Participant] {
        var resolved: [Participant] = [try await accountParticipant(for: actorID, createdBy: actorID, on: database)]
        var seenUserIDs: Set<UUID> = [actorID]

        for rawEmail in friendEmails {
            let email = rawEmail.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard let user = try await User.query(on: database).filter(\.$email == email).first() else {
                throw APIError(status: .notFound, code: "user_not_found", message: "User not found.")
            }
            let userID = try user.requireID()
            guard !seenUserIDs.contains(userID) else { continue }
            try await requireFriendship(actorID: actorID, otherUserID: userID, on: database)
            seenUserIDs.insert(userID)
            resolved.append(try await accountParticipant(for: userID, createdBy: actorID, on: database))
        }

        return resolved
    }

    /// Membuat row guest dari UUID yang sudah dipegang klien.
    ///
    /// UUID-nya dibuat di sisi iOS supaya bill yang ditinggal tidak meninggalkan
    /// baris guest yang tidak terpakai -- baris baru lahir di sini, saat Create
    /// benar-benar ditekan. Karena itu UUID kiriman klien harus dipastikan belum
    /// dipakai siapa pun.
    func createGuests(_ guests: [NewGuestParticipantRequest], actorID: UUID, on database: any Database) async throws -> [Participant] {
        var created: [Participant] = []
        for guest in guests {
            let name = guest.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard (1...80).contains(name.count) else {
                throw APIError(status: .badRequest, code: "invalid_guest_name", message: "Guest name must be 1–80 characters.")
            }
            guard try await Participant.find(guest.id, on: database) == nil else {
                throw APIError(status: .conflict, code: "guest_id_taken", message: "Guest identifier is already in use.")
            }
            let participant = Participant(guestName: name, createdBy: actorID)
            participant.id = guest.id
            try await participant.create(on: database)
            created.append(participant)
        }
        return created
    }

    /// Memastikan setiap participant yang sudah ada memang boleh dipakai actor.
    ///
    /// Tanpa ini, siapa pun bisa menyeret orang asing ke dalam bill-nya hanya
    /// dengan menebak UUID participant.
    func validateExisting(participantIDs: [UUID], actorID: UUID, on database: any Database) async throws {
        guard !participantIDs.isEmpty else { return }
        let participants = try await Participant.query(on: database)
            .filter(\.$id ~~ participantIDs)
            .all()
        guard participants.count == participantIDs.count else {
            throw APIError(status: .badRequest, code: "invalid_expense_participants", message: "Invalid expense participants.")
        }

        for participant in participants {
            if let userID = participant.$user.id {
                guard userID != actorID else { continue }
                try await requireFriendship(actorID: actorID, otherUserID: userID, on: database)
            } else {
                guard participant.$createdBy.id == actorID else {
                    throw APIError(status: .forbidden, code: "guest_not_owned", message: "You can only reuse guests you created.")
                }
            }
        }
    }

    private func requireFriendship(actorID: UUID, otherUserID: UUID, on database: any Database) async throws {
        let friendship = try await Friendship.query(on: database)
            .filter(\.$status == FriendshipStatus.accepted.rawValue)
            .group(.or) { builder in
                builder.group(.and) { pair in
                    pair.filter(\.$requester.$id == actorID).filter(\.$addressee.$id == otherUserID)
                }
                builder.group(.and) { pair in
                    pair.filter(\.$requester.$id == otherUserID).filter(\.$addressee.$id == actorID)
                }
            }
            .first()
        guard friendship != nil else {
            throw APIError(status: .forbidden, code: "not_friends", message: "You can only add friends to a bill.")
        }
    }

    private func accountParticipant(for userID: UUID, createdBy: UUID, on database: any Database) async throws -> Participant {
        if let existing = try await Participant.query(on: database).filter(\.$user.$id == userID).first() {
            return existing
        }
        let participant = Participant(userID: userID, createdBy: createdBy)
        try await participant.save(on: database)
        return participant
    }
}
