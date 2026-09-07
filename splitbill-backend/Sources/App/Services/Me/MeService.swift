import Fluent
import Foundation
import Vapor

/// Agregasi "recent bills" lintas semua grup milik satu user — dipakai Home
/// screen (dan Activity tab, isinya sama) di iOS.
///
/// Sebelumnya ini dihitung di iOS: ambil semua grup, lalu per grup ambil
/// semua expense, lalu per expense ambil detail lengkap (buat lihat
/// settlement) — jadi 1 + N_grup + N_grup×N_expense request HTTP. Di sini
/// semuanya dikerjakan lewat query per-tabel (join/filter, bukan loop
/// per-baris), jadi jumlah query TETAP (~6) berapa pun banyaknya grup/expense
/// milik user tsb.
struct MeService: Sendable {
    /// Batas jumlah expense terbaru yang dikembalikan. Total (`youAreOwedTotal`
    /// / `youOweTotal`) dihitung dari expense yang sama yang dikembalikan ini —
    /// konsisten dengan yang ditampilkan, meskipun secara teori beda dari
    /// "total lintas SEMUA expense sepanjang masa" kalau baris yang lebih
    /// lama sengaja tidak diikutkan. Cukup besar untuk skala data sekarang;
    /// kalau perlu total yang benar2 all-time terpisah dari daftar tampilan,
    /// pisahkan jadi dua query nanti.
    private let recentBillsLimit = 100

    func recentBills(actorID: UUID, on database: any Database) async throws -> RecentBillsResponse {
        guard let myParticipant = try await Participant.query(on: database)
            .filter(\.$user.$id == actorID)
            .first()
        else {
            return .init(youAreOwedTotal: 0, youOweTotal: 0, bills: [])
        }
        let myParticipantID = try myParticipant.requireID()

        // 1) Semua group_id yang jadi member si actor.
        let groupIDs = try await GroupMember.query(on: database)
            .filter(\.$participant.$id == myParticipantID)
            .all()
            .map { $0.$group.id }
        guard !groupIDs.isEmpty else {
            return .init(youAreOwedTotal: 0, youOweTotal: 0, bills: [])
        }

        // 2) Expense terbaru dari grup2 tsb, plus nama grupnya (satu query
        //    dengan eager-load `\.$group`, bukan N query per grup).
        let expenses = try await Expense.query(on: database)
            .filter(\.$group.$id ~~ groupIDs)
            .with(\.$group)
            .sort(\.$occurredAt, .descending)
            .limit(recentBillsLimit)
            .all()
        guard !expenses.isEmpty else {
            return .init(youAreOwedTotal: 0, youOweTotal: 0, bills: [])
        }
        let expenseIDs = try expenses.map { try $0.requireID() }

        // 3) Settlement & adjustment yang melibatkan kita (baik sebagai
        //    pembayar maupun penerima), untuk expense2 tsb — dua query total,
        //    bukan per-expense.
        let settlements = try await Settlement.query(on: database)
            .filter(\.$expense.$id ~~ expenseIDs)
            .group(.or) { or in
                or.filter(\.$fromParticipant.$id == myParticipantID)
                or.filter(\.$toParticipant.$id == myParticipantID)
            }
            .all()
        let adjustments = try await SettlementAdjustment.query(on: database)
            .filter(\.$expense.$id ~~ expenseIDs)
            .group(.or) { or in
                or.filter(\.$fromParticipant.$id == myParticipantID)
                or.filter(\.$toParticipant.$id == myParticipantID)
            }
            .all()

        struct SettlementLike {
            let expenseID: UUID
            let fromParticipantID: UUID
            let toParticipantID: UUID
            let amount: Int64
            let status: String
        }
        let mine: [SettlementLike] =
            settlements.map { .init(expenseID: $0.$expense.id, fromParticipantID: $0.$fromParticipant.id, toParticipantID: $0.$toParticipant.id, amount: $0.amount, status: $0.status) }
            + adjustments.map { .init(expenseID: $0.$expense.id, fromParticipantID: $0.$fromParticipant.id, toParticipantID: $0.$toParticipant.id, amount: $0.amount, status: $0.status) }
        let mineByExpense = Dictionary(grouping: mine, by: { $0.expenseID })

        // 4) Nama tampilan pembayar (`paidByParticipantID`) tiap expense —
        //    satu query gabungan participant+user, bukan per-expense.
        let payerIDs = Array(Set(expenses.map { $0.$paidBy.id }))
        let payerParticipants = try await Participant.query(on: database)
            .filter(\.$id ~~ payerIDs)
            .with(\.$user)
            .all()
        let payerNameByID = try Dictionary(uniqueKeysWithValues: payerParticipants.map {
            (try $0.requireID(), $0.user?.displayName ?? $0.guestName ?? "Guest")
        })

        // 5) Baris `expense_participants` MILIK KITA SENDIRI untuk expense2
        //    di atas -- satu query, dipakai buat tahu expense mana yang
        //    assignment-nya belum kita Accept/Reject (`needsAction` di bawah).
        //    `hasActed`/`rejectedAt` di sini SELALU milik `myParticipantID`,
        //    bukan participant lain, karena difilter eksplisit.
        let myExpenseParticipants = try await ExpenseParticipant.query(on: database)
            .filter(\.$expense.$id ~~ expenseIDs)
            .filter(\.$participant.$id == myParticipantID)
            .all()
        let myExpenseParticipantByExpense = Dictionary(
            uniqueKeysWithValues: myExpenseParticipants.map { ($0.$expense.id, $0) }
        )

        var youAreOwedTotal: Int64 = 0
        var youOweTotal: Int64 = 0
        let bills: [RecentBillResponse] = try expenses.map { expense in
            let related = mineByExpense[try expense.requireID(), default: []]
            var net: Int64 = 0
            var allSettled = true
            for settlement in related {
                let isConfirmed = settlement.status == SettlementStatus.confirmed.rawValue
                if !isConfirmed { allSettled = false }
                guard !isConfirmed else { continue }
                if settlement.toParticipantID == myParticipantID { net += settlement.amount }
                if settlement.fromParticipantID == myParticipantID { net -= settlement.amount }
            }
            if net > 0 { youAreOwedTotal += net }
            if net < 0 { youOweTotal += -net }

            let expenseID = try expense.requireID()
            let myRow = myExpenseParticipantByExpense[expenseID]
            let needsAction = ExpenseStatus(rawValue: expense.status) == .pendingClaims
                && myRow?.hasActed == false
                && myRow?.rejectedAt == nil

            return .init(
                id: expenseID,
                groupID: expense.$group.id,
                groupName: expense.group.name,
                title: expense.title,
                occurredAt: expense.occurredAt,
                netAmount: net,
                isSettled: allSettled,
                payerDisplayName: payerNameByID[expense.$paidBy.id] ?? "Guest",
                needsAction: needsAction
            )
        }

        return .init(youAreOwedTotal: youAreOwedTotal, youOweTotal: youOweTotal, bills: bills)
    }
}
