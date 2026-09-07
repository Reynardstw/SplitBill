import Fluent
import Foundation

final class ExpenseParticipant: Model, @unchecked Sendable {
    static let schema = "expense_participants"

    @ID(key: .id) var id: UUID?
    @Parent(key: "expense_id") var expense: Expense
    @Parent(key: "participant_id") var participant: Participant
    @Field(key: "position") var position: Int
    @Field(key: "has_acted") var hasActed: Bool
    @OptionalField(key: "acted_at") var actedAt: Date?
    /// Diisi saat participant menekan "Reject" pada ringkasan
    /// assignment miliknya (flow satu tombol untuk semua item, bukan
    /// per-item). Tidak menghapus ItemClaim yang sudah ada -- cuma
    /// penanda buat pembuat bill (badge merah) supaya dia yang re-assign
    /// manual. `hasActed` TETAP false saat reject, jadi finalisasi tetap
    /// terblok sampai pembuat bill menyelesaikannya.
    @OptionalField(key: "rejected_at") var rejectedAt: Date?
    @Timestamp(key: "created_at", on: .create) var createdAt: Date?

    init() {}

    init(expenseID: UUID, participantID: UUID, position: Int, hasActed: Bool = false) {
        self.$expense.id = expenseID
        self.$participant.id = participantID
        self.position = position
        self.hasActed = hasActed
    }
}
