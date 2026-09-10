import Fluent
import Foundation
import Vapor

/// Satu-satunya tempat aturan "siapa boleh membuka sebuah bill" ditulis.
///
/// Ada dua bentuk bill sejak grup menjadi opsional:
/// - Bill milik grup terbuka untuk seluruh anggota grup, termasuk yang tidak
///   ikut patungan di bill itu -- ini disengaja, supaya catatan grup transparan.
/// - Bill lepas tidak punya grup, jadi haknya ditarik dari daftar participant
///   bill itu sendiri.
struct ExpenseAccessService: Sendable {
    func assertCanRead(expense: Expense, actorID: UUID, on database: any Database) async throws {
        guard try await canRead(expense: expense, actorID: actorID, on: database) else {
            throw APIError(status: .notFound, code: "expense_not_found", message: "Expense not found.")
        }
    }

    func canRead(expense: Expense, actorID: UUID, on database: any Database) async throws -> Bool {
        guard let actorParticipant = try await Participant.query(on: database)
            .filter(\.$user.$id == actorID)
            .first()
        else {
            return false
        }
        let actorParticipantID = try actorParticipant.requireID()

        if let groupID = expense.$group.id {
            return try await GroupMember.query(on: database)
                .filter(\.$group.$id == groupID)
                .filter(\.$participant.$id == actorParticipantID)
                .filter(\.$status == GroupMemberStatus.accepted.rawValue)
                .first() != nil
        }

        return try await ExpenseParticipant.query(on: database)
            .filter(\.$expense.$id == expense.requireID())
            .filter(\.$participant.$id == actorParticipantID)
            .first() != nil
    }
}
