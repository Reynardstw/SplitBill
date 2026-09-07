import Fluent
import Foundation
import Vapor

/// `swift run SplitbillBackend seed --yes` — mengosongkan SEMUA data
/// transaksional (users, friendships, groups, expenses, settlements, dst;
/// tabel migration history TIDAK disentuh) lalu mengisi ulang dengan data
/// dummy: beberapa akun, pertemanan, grup campuran user+guest, dan beberapa
/// contoh expense — supaya app punya data yang representatif untuk testing
/// tanpa perlu isi manual lewat UI satu-satu.
///
/// Sengaja dibuat sebagai `Command` terpisah (bukan bagian dari `migrate`)
/// supaya tidak pernah ke-trigger otomatis di production — mirip pola
/// `migrate --yes` yang sudah biasa dipakai, `--yes` di sini wajib supaya
/// tidak ada yang tidak sengaja menghapus data lewat auto-complete terminal.
struct SeedCommand: AsyncCommand {
    struct Signature: CommandSignature {
        @Flag(name: "yes", help: "Konfirmasi bahwa SEMUA data akan dihapus dan diganti data dummy.")
        var yes: Bool
    }

    var help: String { "Hapus semua data lalu isi dengan data dummy untuk development/testing." }

    /// Password yang sama dipakai untuk semua akun dummy — memudahkan login
    /// manual saat testing tanpa perlu mengingat banyak password berbeda.
    private let dummyPassword = "password123"

    func run(using context: CommandContext, signature: Signature) async throws {
        guard signature.yes else {
            context.console.warning("Ini akan MENGHAPUS SEMUA DATA dan menggantinya dengan data dummy. Jalankan ulang dengan --yes untuk konfirmasi.")
            return
        }

        let app = context.application
        let db = app.db

        context.console.info("Menghapus data lama…")
        try await wipeAllData(on: db)

        context.console.info("Membuat user dummy…")
        let users = try await makeUsers(on: db)

        context.console.info("Membuat pertemanan…")
        try await makeFriendships(users: users, on: db)

        context.console.info("Membuat grup…")
        let groups = try await makeGroups(users: users, on: db)

        context.console.info("Membuat expense contoh…")
        try await makeExpenses(groups: groups, on: db, app: app)

        context.console.success("Seed selesai. Semua akun dummy pakai password: \(dummyPassword)")
        for user in users {
            context.console.print("  - \(user.email)")
        }
    }

    // MARK: - Wipe

    /// Urutan hapus mengikuti arah foreign key (anak dulu baru induk) supaya
    /// tidak kena constraint `onDelete: .restrict`/default. Tabel migration
    /// history Fluent (`_fluent_migrations`) sengaja tidak disentuh.
    private func wipeAllData(on db: any Database) async throws {
        try await ExpenseDiscountAllocation.query(on: db).delete()
        try await ItemClaim.query(on: db).delete()
        try await SettlementAdjustment.query(on: db).delete()
        try await Settlement.query(on: db).delete()
        try await ExpenseEditLog.query(on: db).delete()
        try await ExpenseItem.query(on: db).delete()
        try await ExpenseParticipant.query(on: db).delete()
        try await Expense.query(on: db).delete()
        try await GuestReportToken.query(on: db).delete()
        try await GroupMember.query(on: db).delete()
        try await BillGroup.query(on: db).delete()
        try await Participant.query(on: db).delete()
        try await Friendship.query(on: db).delete()
        try await RefreshToken.query(on: db).delete()
        try await User.query(on: db).delete()
    }

    // MARK: - Users

    private func makeUsers(on db: any Database) async throws -> [User] {
        let passwordHash = try Bcrypt.hash(dummyPassword)
        let seedUsers: [(email: String, name: String)] = [
            ("admin@splitbill.test", "Kendse"),
            ("rina@splitbill.test", "Rina"),
            ("budi@splitbill.test", "Budi"),
            ("citra@splitbill.test", "Citra"),
            ("dimas@splitbill.test", "Dimas"),
        ]
        var users: [User] = []
        for seed in seedUsers {
            let user = User(email: seed.email, displayName: seed.name, passwordHash: passwordHash)
            try await user.save(on: db)
            let userID = try user.requireID()
            try await Participant(userID: userID, createdBy: userID).save(on: db)
            users.append(user)
        }
        return users
    }

    // MARK: - Friendships

    /// `admin` (user pertama, dipakai untuk login utama saat testing)
    /// berteman dengan semua user lain. Rina & Budi juga saling berteman
    /// supaya ada contoh grup yang membernya bukan cuma "admin + X". Dimas
    /// sengaja punya SATU pending request masuk ke admin (belum di-accept)
    /// supaya section "Permintaan masuk" di FriendsScreen ada isinya.
    private func makeFriendships(users: [User], on db: any Database) async throws {
        let admin = users[0]
        let rina = users[1]
        let budi = users[2]
        let citra = users[3]
        let dimas = users[4]

        try await friend(admin, rina, status: .accepted, on: db)
        try await friend(admin, budi, status: .accepted, on: db)
        try await friend(admin, citra, status: .accepted, on: db)
        try await friend(rina, budi, status: .accepted, on: db)
        // Dimas -> admin, masih pending (belum di-accept admin).
        try await friend(dimas, admin, status: .pending, on: db)
    }

    private func friend(_ from: User, _ to: User, status: FriendshipStatus, on db: any Database) async throws {
        let fromID = try from.requireID()
        let toID = try to.requireID()
        let key = [fromID.uuidString.lowercased(), toID.uuidString.lowercased()].sorted().joined(separator: ":")
        let friendship = Friendship(requesterID: fromID, addresseeID: toID, pairKey: key, status: status)
        try await friendship.save(on: db)
    }

    // MARK: - Groups

    private struct SeedGroup {
        let group: BillGroup
        /// Participant milik akun asli (bukan guest), sudah termasuk creator.
        let memberParticipantIDsByUserEmail: [String: UUID]
        let guestParticipantIDs: [String: UUID]
    }

    /// Tiga grup dengan bentuk berbeda supaya Home/Groups/GroupDetail punya
    /// variasi saat ditest: (1) trip campuran user + 1 guest, (2) grup kos
    /// cuma 2 user, (3) grup kantor dengan 2 guest (belum py akun sama
    /// sekali) untuk mengetes alur guest-report.
    private func makeGroups(users: [User], on db: any Database) async throws -> [SeedGroup] {
        let admin = users[0]
        let rina = users[1]
        let budi = users[2]
        let citra = users[3]
        let adminID = try admin.requireID()
        let rinaID = try rina.requireID()
        let budiID = try budi.requireID()
        let citraID = try citra.requireID()

        let tripGroup = try await createGroup(name: "Trip Bali", createdBy: adminID, on: db)
        let tripAdminParticipant = try await accountParticipant(for: adminID, createdBy: adminID, on: db)
        let tripRinaParticipant = try await accountParticipant(for: rinaID, createdBy: adminID, on: db)
        let tripBudiParticipant = try await accountParticipant(for: budiID, createdBy: adminID, on: db)
        let tripGuestParticipant = Participant(guestName: "Made (lokal)", createdBy: adminID)
        try await tripGuestParticipant.save(on: db)
        try await addMembership(groupID: tripGroup.requireID(), participantID: tripAdminParticipant.requireID(), role: .admin, on: db)
        try await addMembership(groupID: tripGroup.requireID(), participantID: tripRinaParticipant.requireID(), role: .member, on: db)
        try await addMembership(groupID: tripGroup.requireID(), participantID: tripBudiParticipant.requireID(), role: .member, on: db)
        try await addMembership(groupID: tripGroup.requireID(), participantID: tripGuestParticipant.requireID(), role: .member, on: db)

        let kosGroup = try await createGroup(name: "Kos Anggrek", createdBy: adminID, on: db)
        let kosAdminParticipant = tripAdminParticipant
        let kosCitraParticipant = try await accountParticipant(for: citraID, createdBy: adminID, on: db)
        try await addMembership(groupID: kosGroup.requireID(), participantID: kosAdminParticipant.requireID(), role: .admin, on: db)
        try await addMembership(groupID: kosGroup.requireID(), participantID: kosCitraParticipant.requireID(), role: .member, on: db)

        let kantorGroup = try await createGroup(name: "Kantor Lantai 5", createdBy: adminID, on: db)
        let kantorAdminParticipant = tripAdminParticipant
        let kantorGuest1 = Participant(guestName: "Pak Joko (OB)", createdBy: adminID)
        let kantorGuest2 = Participant(guestName: "Bu Sri (Katering)", createdBy: adminID)
        try await kantorGuest1.save(on: db)
        try await kantorGuest2.save(on: db)
        try await addMembership(groupID: kantorGroup.requireID(), participantID: kantorAdminParticipant.requireID(), role: .admin, on: db)
        try await addMembership(groupID: kantorGroup.requireID(), participantID: kantorGuest1.requireID(), role: .member, on: db)
        try await addMembership(groupID: kantorGroup.requireID(), participantID: kantorGuest2.requireID(), role: .member, on: db)

        return [
            SeedGroup(
                group: tripGroup,
                memberParticipantIDsByUserEmail: [
                    admin.email: try tripAdminParticipant.requireID(),
                    rina.email: try tripRinaParticipant.requireID(),
                    budi.email: try tripBudiParticipant.requireID(),
                ],
                guestParticipantIDs: ["Made (lokal)": try tripGuestParticipant.requireID()]
            ),
            SeedGroup(
                group: kosGroup,
                memberParticipantIDsByUserEmail: [
                    admin.email: try kosAdminParticipant.requireID(),
                    citra.email: try kosCitraParticipant.requireID(),
                ],
                guestParticipantIDs: [:]
            ),
            SeedGroup(
                group: kantorGroup,
                memberParticipantIDsByUserEmail: [admin.email: try kantorAdminParticipant.requireID()],
                guestParticipantIDs: [
                    "Pak Joko (OB)": try kantorGuest1.requireID(),
                    "Bu Sri (Katering)": try kantorGuest2.requireID(),
                ]
            ),
        ]
    }

    private func createGroup(name: String, createdBy: UUID, on db: any Database) async throws -> BillGroup {
        let group = BillGroup(name: name, createdBy: createdBy)
        try await group.save(on: db)
        return group
    }

    private func accountParticipant(for userID: UUID, createdBy: UUID, on db: any Database) async throws -> Participant {
        if let existing = try await Participant.query(on: db).filter(\.$user.$id == userID).first() {
            return existing
        }
        let participant = Participant(userID: userID, createdBy: createdBy)
        try await participant.save(on: db)
        return participant
    }

    private func addMembership(groupID: UUID, participantID: UUID, role: GroupMemberRole, on db: any Database) async throws {
        try await GroupMember(groupID: groupID, participantID: participantID, role: role).save(on: db)
    }

    // MARK: - Expenses

    /// Dipanggil lewat `ExpenseCreationService` yang sama dengan yang
    /// dipakai endpoint API asli, supaya perhitungan discount/tax/service
    /// dan validasi participant tetap konsisten dengan business logic yang
    /// sudah ada — bukan insert manual yang gampang meleset dari constraint.
    private func makeExpenses(groups: [SeedGroup], on db: any Database, app: Application) async throws {
        let service = ExpenseCreationService()
        let trip = groups[0]
        let kos = groups[1]
        let kantor = groups[2]

        guard let adminID = try await User.query(on: db).filter(\.$email == "admin@splitbill.test").first()?.requireID() else {
            return
        }

        if let payer = trip.memberParticipantIDsByUserEmail["admin@splitbill.test"] {
            _ = try await service.create(
                groupID: try trip.group.requireID(),
                input: CreateExpenseRequest(
                    title: "Sewa mobil + bensin",
                    paidByParticipantID: payer,
                    participantIDs: nil,
                    items: [
                        .init(name: "Sewa mobil 3 hari", quantity: 1, totalPrice: 900_000),
                        .init(name: "Bensin", quantity: 1, totalPrice: 250_000),
                    ],
                    discount: nil,
                    tax: nil,
                    service: nil,
                    declaredTotal: 1_150_000,
                    occurredAt: Date().addingTimeInterval(-3 * 24 * 60 * 60),
                    idempotencyKey: "seed-trip-mobil"
                ),
                actorID: adminID,
                on: db
            )
        }

        if let payer = trip.memberParticipantIDsByUserEmail["admin@splitbill.test"] {
            _ = try await service.create(
                groupID: try trip.group.requireID(),
                input: CreateExpenseRequest(
                    title: "Makan malam seafood",
                    paidByParticipantID: payer,
                    participantIDs: nil,
                    items: [
                        .init(name: "Ikan bakar", quantity: 2, totalPrice: 180_000),
                        .init(name: "Cumi goreng", quantity: 1, totalPrice: 65_000),
                        .init(name: "Es teh", quantity: 4, totalPrice: 40_000),
                    ],
                    discount: nil,
                    tax: .init(inputKind: .percentage, value: 1_000, included: false),
                    service: .init(inputKind: .percentage, value: 500, included: false),
                    declaredTotal: 327_750,
                    occurredAt: Date().addingTimeInterval(-2 * 24 * 60 * 60),
                    idempotencyKey: "seed-trip-seafood"
                ),
                actorID: adminID,
                on: db
            )
        }

        if let payer = kos.memberParticipantIDsByUserEmail["admin@splitbill.test"] {
            _ = try await service.create(
                groupID: try kos.group.requireID(),
                input: CreateExpenseRequest(
                    title: "Listrik & air bulan ini",
                    paidByParticipantID: payer,
                    participantIDs: nil,
                    items: [
                        .init(name: "Token listrik", quantity: 1, totalPrice: 250_000),
                        .init(name: "Iuran air", quantity: 1, totalPrice: 60_000),
                    ],
                    discount: nil,
                    tax: nil,
                    service: nil,
                    declaredTotal: 310_000,
                    occurredAt: Date().addingTimeInterval(-24 * 60 * 60),
                    idempotencyKey: "seed-kos-listrik"
                ),
                actorID: adminID,
                on: db
            )
        }

        if let payer = kantor.memberParticipantIDsByUserEmail["admin@splitbill.test"] {
            _ = try await service.create(
                groupID: try kantor.group.requireID(),
                input: CreateExpenseRequest(
                    title: "Nasi kotak rapat",
                    paidByParticipantID: payer,
                    participantIDs: nil,
                    items: [
                        .init(name: "Nasi kotak", quantity: 10, totalPrice: 500_000),
                    ],
                    discount: .init(mode: StoredDiscountMode.proportional, inputKind: .nominal, value: 50_000, itemPositions: nil, manualAllocations: nil),
                    tax: nil,
                    service: nil,
                    declaredTotal: 450_000,
                    occurredAt: Date(),
                    idempotencyKey: "seed-kantor-nasikotak"
                ),
                actorID: adminID,
                on: db
            )
        }
    }
}
