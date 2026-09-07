import Foundation
import Vapor

/// Response buat `GET /me/recent-bills` — agregat lintas semua grup si
/// actor, dihitung sekali di backend (bukan di-loop dari iOS per grup/expense
/// seperti sebelumnya) supaya jumlah query tetap konstan berapa pun banyaknya
/// grup/expense. Lihat `MeService.recentBills` untuk detail query-nya.
struct RecentBillsResponse: Content {
    /// Total uang yang seharusnya kita TERIMA, dijumlah dari semua expense
    /// (settlement/adjustment masuk yang belum `confirmed`).
    let youAreOwedTotal: Int64
    /// Total uang yang seharusnya kita BAYAR (settlement/adjustment keluar
    /// yang belum `confirmed`).
    let youOweTotal: Int64
    let bills: [RecentBillResponse]
}

struct RecentBillResponse: Content {
    let id: UUID
    let groupID: UUID
    let groupName: String
    let title: String
    let occurredAt: Date
    /// Positif = kita dapat uang, negatif = kita yang berutang, 0 = impas/tidak
    /// ada settlement yang melibatkan kita di expense ini.
    let netAmount: Int64
    /// `true` kalau semua settlement yang melibatkan kita di expense ini
    /// sudah `confirmed` (termasuk kalau memang tidak ada settlement yang
    /// melibatkan kita sama sekali).
    let isSettled: Bool
    let payerDisplayName: String
    /// `true` kalau bill ini masih `pendingClaims` DAN si actor punya
    /// assignment (dari pembuat bill) yang belum di-Accept/Reject
    /// (`hasActed == false && rejectedAt == nil`). Dipakai Home screen buat
    /// filter "Incoming" -- bill yang butuh tindakan dari kita.
    let needsAction: Bool
}
