import Fluent
import SQLKit

/// Bill tidak lagi wajib menempel pada sebuah grup.
///
/// - `expenses.group_id` menjadi nullable: bill ad-hoc (gabungan teman/tamu
///   yang bukan satu grup utuh) disimpan tanpa grup sama sekali, sehingga tidak
///   perlu lagi membuat grup bayangan "Bill: ..." hanya sebagai wadah izin akses.
/// - Foreign key diubah dari `ON DELETE CASCADE` menjadi `ON DELETE SET NULL`:
///   menghapus grup tidak lagi ikut menghapus riwayat bill-nya, bill cukup
///   berubah menjadi bill lepas.
struct MakeExpenseGroupOptional: AsyncMigration {
    func prepare(on database: any Database) async throws {
        guard let sql = database as? any SQLDatabase else { return }

        try await sql.raw("ALTER TABLE expenses ALTER COLUMN group_id DROP NOT NULL").run()

        // Nama constraint FK tidak di-hardcode -- dicari dulu supaya migration
        // tetap jalan apa pun penamaan yang dipakai saat tabel dibuat.
        try await sql.raw("""
        DO $$
        DECLARE
            con_name TEXT;
        BEGIN
            SELECT tc.constraint_name INTO con_name
            FROM information_schema.table_constraints tc
            JOIN information_schema.constraint_column_usage ccu
              ON tc.constraint_name = ccu.constraint_name
            WHERE tc.table_name = 'expenses'
              AND tc.constraint_type = 'FOREIGN KEY'
              AND ccu.table_name = 'groups';
            IF con_name IS NOT NULL THEN
                EXECUTE format('ALTER TABLE expenses DROP CONSTRAINT %I', con_name);
            END IF;
        END $$
        """).run()

        try await sql.raw("""
        ALTER TABLE expenses
        ADD CONSTRAINT expenses_group_id_fkey
        FOREIGN KEY (group_id) REFERENCES groups(id) ON DELETE SET NULL
        """).run()

        try await sql.raw("CREATE INDEX IF NOT EXISTS expenses_group_id_idx ON expenses (group_id)").run()
    }

    /// Sengaja dibiarkan gagal kalau sudah ada bill tanpa grup.
    ///
    /// Mengembalikan `NOT NULL` berarti bill lepas harus dibuang atau
    /// ditempelkan ke grup karangan -- dua-duanya menghancurkan data diam-diam.
    /// Lebih baik Postgres menolak dengan jelas supaya keputusannya diambil manusia.
    func revert(on database: any Database) async throws {
        guard let sql = database as? any SQLDatabase else { return }

        try await sql.raw("DROP INDEX IF EXISTS expenses_group_id_idx").run()
        try await sql.raw("ALTER TABLE expenses DROP CONSTRAINT IF EXISTS expenses_group_id_fkey").run()
        try await sql.raw("ALTER TABLE expenses ALTER COLUMN group_id SET NOT NULL").run()
        try await sql.raw("""
        ALTER TABLE expenses
        ADD CONSTRAINT expenses_group_id_fkey
        FOREIGN KEY (group_id) REFERENCES groups(id) ON DELETE CASCADE
        """).run()
    }
}
