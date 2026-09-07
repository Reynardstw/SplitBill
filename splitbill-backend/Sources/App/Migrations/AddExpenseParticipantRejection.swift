import Fluent
import SQLKit

/// Menambah `rejected_at` di `expense_participants` -- dipakai flow baru
/// "pembuat bill assign semua di awal, participant lain tinggal Accept/Reject
/// SATU tombol untuk seluruh assignment miliknya" (bukan per-item lagi).
///
/// Reject TIDAK men-set `has_acted = true` dan TIDAK menghapus ItemClaim yang
/// sudah dibuat pembuat bill -- assignment-nya tetap ada, cuma ditandai
/// "ditolak" biar pembuat bill lihat badge merah di UI dan bisa re-assign
/// manual. Karena `has_acted` tetap false, `ExpenseFinalizationService.
/// everyAccountActed` tetap mem-blok finalisasi sampai pembuat bill
/// menyelesaikannya (assign ulang lalu participant accept, atau timeout).
struct AddExpenseParticipantRejection: AsyncMigration {
    func prepare(on database: any Database) async throws {
        guard let sql = database as? any SQLDatabase else { return }
        try await sql.raw("ALTER TABLE expense_participants ADD COLUMN rejected_at TIMESTAMPTZ").run()
    }

    func revert(on database: any Database) async throws {
        guard let sql = database as? any SQLDatabase else { return }
        try await sql.raw("ALTER TABLE expense_participants DROP COLUMN rejected_at").run()
    }
}
