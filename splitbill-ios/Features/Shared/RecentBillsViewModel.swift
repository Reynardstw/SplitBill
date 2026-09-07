import Foundation
import Observation
import SwiftUI

/// Satu bill di daftar "Recent Bills"/"Activity" — dipakai lintas Home dan
/// Activity tab supaya keduanya selalu nampilin data yang sama persis.
struct RecentBillItem: Identifiable, Hashable, Sendable {
    enum PaymentBadge: Hashable, Sendable {
        case paid
        case unpaid
    }

    let id: UUID
    let groupID: UUID
    let title: String
    let occurredAt: Date
    /// Positif = kamu dapat uang (owed to you), negatif = kamu yang berutang.
    let netAmount: Int64
    let badge: PaymentBadge
    let avatarInitials: String
    let avatarColorHex: String
    /// `true` kalau bill ini masih menunggu KITA Accept/Reject assignment
    /// yang dibuat pembuat bill -- dipakai segment "Incoming" + badge
    /// kuning di Home. Lihat `MeService.recentBills` di backend.
    let needsAction: Bool
}

enum HomeFilter: CaseIterable {
    case all
    case oweYou
    case youOwe

    var title: String {
        switch self {
        case .all: "All"
        case .oweYou: "Owe you"
        case .youOwe: "You owe"
        }
    }
}

/// View model bersama buat Home (ringkasan + list) dan Activity (list saja).
/// Datanya narik dari satu endpoint agregat backend (`GET /me/recent-bills`,
/// lihat `MeClient`) — bukan loop per-grup/per-expense dari iOS seperti versi
/// sebelumnya, supaya jumlah request tetap konstan berapa pun banyaknya
/// grup/bill milik user.
@MainActor
@Observable
final class RecentBillsViewModel {
    private(set) var youAreOwedTotal: Int64 = 0
    private(set) var youOweTotal: Int64 = 0
    private(set) var recentBills: [RecentBillItem] = []
    private(set) var isLoading = false
    private(set) var errorMessage: String?
    var selectedFilter: HomeFilter = .all

    private let meClient: any MeClient

    var filteredBills: [RecentBillItem] {
        switch selectedFilter {
        case .all: recentBills
        case .oweYou: recentBills.filter { $0.netAmount > 0 }
        case .youOwe: recentBills.filter { $0.netAmount < 0 }
        }
    }

    /// Bill yang pembuatnya sudah assign ke kita tapi belum kita
    /// Accept/Reject -- dipakai section "Incoming Bills" terpisah di Home
    /// (BUKAN bagian dari `filteredBills`/segmented control All/Owe you/You
    /// owe, section ini section sendiri dengan judul sendiri).
    var incomingBills: [RecentBillItem] {
        recentBills.filter { $0.needsAction }
    }

    init(meClient: any MeClient) {
        self.meClient = meClient
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let summary = try await meClient.recentBills()
            youAreOwedTotal = summary.youAreOwedTotal
            youOweTotal = summary.youOweTotal
            recentBills = summary.bills.map { bill in
                RecentBillItem(
                    id: bill.id,
                    groupID: bill.groupID,
                    title: bill.title,
                    occurredAt: bill.occurredAt,
                    netAmount: bill.netAmount,
                    badge: bill.isSettled ? .paid : .unpaid,
                    avatarInitials: initials(from: bill.payerDisplayName),
                    avatarColorHex: avatarColorHex(for: bill.groupID),
                    needsAction: bill.needsAction
                )
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func initials(from name: String) -> String {
        let parts = name.split(separator: " ").prefix(2)
        let letters = parts.compactMap { $0.first }.map { String($0).uppercased() }
        return letters.isEmpty ? "?" : letters.joined()
    }

    /// Warna avatar deterministik dari group id, biar tiap grup konsisten
    /// warnanya tiap kali di-render tanpa perlu nyimpen state tambahan.
    private func avatarColorHex(for groupID: UUID) -> String {
        let palette = ["#006FFF", "#D800F9", "#FFDD00", "#0FC63D", "#FF6B00"]
        let index = abs(groupID.uuidString.hashValue) % palette.count
        return palette[index]
    }
}

// MARK: - Recent bill row (dipakai Home & Activity)

struct RecentBillRow: View {
    let bill: RecentBillItem

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(Color(hex: bill.avatarColorHex))
                Text(bill.avatarInitials)
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 40, height: 40)

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(bill.title)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(Color(hex: "#1C1C1E"))
                    Spacer()
                    Text(CurrencyFormatter.signedShort(bill.netAmount))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(bill.netAmount >= 0 ? Color(hex: "#0FC63D") : Color(hex: "#FF3B30"))
                }
                HStack {
                    Text(bill.occurredAt, format: .dateTime.day().month(.wide))
                        .font(.system(size: 12))
                        .foregroundStyle(Color(hex: "#1C1C1E"))
                    Spacer()
                    // Bill yang masih menunggu Accept/Reject kita belum
                    // punya settlement yang relevan sama sekali -- badge
                    // Paid/Unpaid biasa jadi kurang pas (dan menyesatkan,
                    // "Unpaid" kesannya cuma soal transfer duit, padahal ini
                    // bahkan belum kita ACC). Ganti sama badge khusus.
                    if bill.needsAction {
                        NeedsActionBadgeView()
                    } else {
                        BadgeView(badge: bill.badge)
                    }
                }
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 10)
        .frame(height: 77)
        .background(RoundedRectangle(cornerRadius: 25).fill(.white))
    }
}

struct NeedsActionBadgeView: View {
    var body: some View {
        Text("Perlu di-accept")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(Color(hex: "#B25900"))
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color(hex: "#FFF3CD"))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(Color(hex: "#FFCC00"), lineWidth: 0.3)
                    )
            )
    }
}

struct BadgeView: View {
    let badge: RecentBillItem.PaymentBadge

    var body: some View {
        Text(badge == .paid ? "Paid" : "Unpaid")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(badge == .paid ? Color(hex: "#0FC63D") : Color(hex: "#B25900"))
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 6)
                    .fill(badge == .paid ? Color(hex: "#D4FFDF") : Color(hex: "#FFE7CF"))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(badge == .paid ? Color(hex: "#0FC63D") : Color(hex: "#B25900"), lineWidth: 0.3)
                    )
            )
    }
}

// MARK: - Helpers

extension Color {
    static let homeBackground = Color(hex: "#F5F5F4")

    init(hex: String) {
        let scanner = Scanner(string: hex.trimmingCharacters(in: CharacterSet(charactersIn: "#")))
        var rgb: UInt64 = 0
        scanner.scanHexInt64(&rgb)
        let r = Double((rgb & 0xFF0000) >> 16) / 255
        let g = Double((rgb & 0x00FF00) >> 8) / 255
        let b = Double(rgb & 0x0000FF) / 255
        self.init(red: r, green: g, blue: b)
    }
}

enum CurrencyFormatter {
    static func rupiah(_ amount: Int64) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = "."
        let number = formatter.string(from: NSNumber(value: amount)) ?? "\(amount)"
        return "Rp. \(number)"
    }

    static func signedShort(_ amount: Int64) -> String {
        let sign = amount >= 0 ? "+" : "-"
        return "\(sign)\(rupiah(abs(amount)))"
    }
}
