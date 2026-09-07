import Fluent
import Foundation
import Vapor

struct ItemClaimService: Sendable {
    private let finalization = ExpenseFinalizationService()

    func claim(
        itemID: UUID,
        participantID: UUID,
        actorID: UUID,
        on database: any Database
    ) async throws -> Expense {
        let expenseID = try await database.transaction { transaction -> UUID in
            guard let item = try await ExpenseItem.find(itemID, on: transaction),
                  let expense = try await Expense.find(item.$expense.id, on: transaction),
                  ExpenseStatus(rawValue: expense.status) == .pendingClaims
            else {
                throw APIError(status: .conflict, code: "expense_not_claimable", message: "Expense tidak dapat diklaim.")
            }
            let expenseID = try expense.requireID()
            // Cuma existence-check bahwa participantID TARGET (yang mau
            // diberi assignment) beneran terdaftar di expense ini -- bukan
            // dipakai buat baca field-nya (guard lama yang butuh
            // `target.participant.user` sudah dihapus, lihat komentar di
            // bawah), jadi tidak perlu eager-load relasi apa pun.
            let targetExists = try await ExpenseParticipant.query(on: transaction)
                .filter(\.$expense.$id == expenseID)
                .filter(\.$participant.$id == participantID)
                .first() != nil
            guard let actorParticipant = try await Participant.query(on: transaction)
                .filter(\.$user.$id == actorID)
                .first(),
                  let actorExpenseParticipant = try await ExpenseParticipant.query(on: transaction)
                .filter(\.$expense.$id == expenseID)
                .filter(\.$participant.$id == actorParticipant.requireID())
                .first(),
                  targetExists
            else {
                throw APIError(status: .forbidden, code: "expense_participant_required", message: "Participant tidak termasuk dalam expense.")
            }

            // Siapa pun yang JADI PARTICIPANT expense ini boleh assign item ke
            // participant lain (termasuk yang berakun) -- ini yang bikin
            // pembuat expense bisa langsung nentuin "si ini makan, si ini
            // enggak" sekaligus pas bikin expense, bukan nunggu tiap orang
            // klaim satu-satu belakangan.
            //
            // TAPI assignment ke participant BERAKUN oleh ORANG LAIN (bukan
            // self-claim) TIDAK otomatis di-anggap "acc" oleh yang bersangkutan
            // -- `hasActed` di bawah cuma nge-set milik ACTOR (yang manggil
            // endpoint ini), bukan milik target. Jadi expense TETAP nyangkut
            // di status pendingClaims sampai target-nya sendiri yang membuka
            // expense dan mengonfirmasi (submit ulang claim yang sama, atau
            // markNoItems), which sets hasActed miliknya sendiri jadi true --
            // lihat ExpenseFinalizationService.everyAccountActed. Proteksi
            // "gak bisa sepihak nge-charge orang berakun tanpa dia setuju"
            // tetap terjaga lewat mekanisme itu, bukan lewat guard blokir di
            // sini.
            let isSelfClaim = participantID == (try actorParticipant.requireID())

            if try await ItemClaim.query(on: transaction)
                .filter(\.$item.$id == itemID)
                .filter(\.$participant.$id == participantID)
                .first() == nil
            {
                do {
                    try await ItemClaim(
                        itemID: itemID,
                        participantID: participantID,
                        assignedBy: isSelfClaim ? nil : actorID
                    ).save(on: transaction)
                } catch let error as any DatabaseError where error.isConstraintFailure {
                    // A retry racing the original claim is idempotent.
                }
            }
            actorExpenseParticipant.hasActed = true
            actorExpenseParticipant.actedAt = Date()
            try await actorExpenseParticipant.update(on: transaction)
            return expenseID
        }
        return try await finalization.attempt(expenseID: expenseID, actorID: actorID, on: database)
    }

    /// Satu keputusan Accept/Reject untuk SELURUH item yang sudah di-assign
    /// ke participant ini sekaligus -- dipanggil dari banner ringkasan di
    /// `ExpenseDetailScreen`, bukan tombol per-item. Hanya participant yang
    /// bersangkutan sendiri yang boleh merespons assignment miliknya
    /// (`actorID` harus match `participantID` target).
    ///
    /// Accept: menandai `hasActed = true` -- sama seperti self-claim/markNoItems,
    /// ini yang dibaca `ExpenseFinalizationService.everyAccountActed`. Reject:
    /// menandai `rejectedAt` TANPA mengubah `hasActed` atau menghapus ItemClaim
    /// yang sudah ada -- assignment pembuat bill tetap tercatat, cuma ditandai
    /// "ditolak" biar pembuat bill lihat badge merah dan re-assign manual;
    /// finalisasi tetap terblok karena `hasActed` masih false.
    func respond(
        expenseID: UUID,
        participantID: UUID,
        decision: AssignmentDecision,
        actorID: UUID,
        on database: any Database
    ) async throws -> Expense {
        try await database.transaction { transaction in
            guard let actorParticipant = try await Participant.query(on: transaction)
                .filter(\.$user.$id == actorID)
                .first(),
                  try actorParticipant.requireID() == participantID
            else {
                throw APIError(status: .forbidden, code: "expense_participant_required", message: "Hanya participant yang bersangkutan yang bisa merespons assignment ini.")
            }
            guard let row = try await ExpenseParticipant.query(on: transaction)
                .filter(\.$expense.$id == expenseID)
                .filter(\.$participant.$id == participantID)
                .first()
            else {
                throw APIError(status: .forbidden, code: "expense_participant_required", message: "Participant tidak termasuk dalam expense.")
            }
            switch decision {
            case .accept:
                row.hasActed = true
                row.actedAt = Date()
                row.rejectedAt = nil
            case .reject:
                row.rejectedAt = Date()
            }
            try await row.update(on: transaction)
        }
        return try await finalization.attempt(expenseID: expenseID, actorID: actorID, on: database)
    }

    func markNoItems(expenseID: UUID, actorID: UUID, on database: any Database) async throws -> Expense {
        try await database.transaction { transaction in
            guard let actorParticipant = try await Participant.query(on: transaction)
                .filter(\.$user.$id == actorID)
                .first(),
                  let row = try await ExpenseParticipant.query(on: transaction)
                .filter(\.$expense.$id == expenseID)
                .filter(\.$participant.$id == actorParticipant.requireID())
                .first()
            else {
                throw APIError(status: .forbidden, code: "expense_participant_required", message: "Participant tidak termasuk dalam expense.")
            }
            row.hasActed = true
            row.actedAt = Date()
            try await row.update(on: transaction)
        }
        return try await finalization.attempt(expenseID: expenseID, actorID: actorID, on: database)
    }
}
