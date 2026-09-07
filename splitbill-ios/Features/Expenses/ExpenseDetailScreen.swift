import SwiftUI

struct ExpenseDetailScreen: View {
    @State private var model: ExpenseDetailViewModel
    private let currentUserID: UUID?

    init(expenseID: UUID, currentUserID: UUID?, client: any ExpenseClient) {
        _model = State(initialValue: .init(expenseID: expenseID, client: client))
        self.currentUserID = currentUserID
    }

    var body: some View {
        List {
            if let expense = model.expense {
                Section("Ringkasan") {
                    LabeledContent("Status", value: expense.status == .final ? "Final" : "Menunggu claim")
                    LabeledContent("Total", value: IDRFormatter.string(from: expense.declaredTotal))
                    LabeledContent("Versi finansial", value: String(expense.financialVersion))
                }
                // Status Accept/Reject tiap participant berakun -- badge
                // merah di sini adalah cara PEMBUAT BILL tahu siapa yang
                // menolak assignment-nya (lihat penjelasan di banner
                // Accept/Reject di bawah), supaya dia tahu siapa yang perlu
                // di-assign ulang tanpa harus mencari-cari di tiap item.
                if expense.status == .pendingClaims {
                    Section("Participant") {
                        ForEach(expense.participants, id: \.participantID) { participant in
                            HStack {
                                Text(participant.displayName)
                                Spacer()
                                if participant.kind == "guest" {
                                    Text("Guest").font(.caption).foregroundStyle(.secondary)
                                } else if participant.rejectedAt != nil {
                                    Label("Menolak", systemImage: "xmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(.red)
                                } else if participant.hasActed {
                                    Label("Accept", systemImage: "checkmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(.green)
                                } else {
                                    Text("Menunggu").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
                // Pembuat bill yang menentukan SEMUA -- siapa bayar, siapa
                // makan apa -- sekaligus di awal. Participant lain di sini
                // TIDAK menentukan apa pun sendiri: cuma dapat notifikasi
                // "ada bill baru buat kamu" berisi ringkasan, lalu tinggal
                // Accept atau Reject untuk SELURUH bagiannya sekaligus (satu
                // keputusan, bukan per item). Accept -> hasActed jadi true,
                // ini yang memenuhi syarat finalisasi. Reject -> assignment
                // TIDAK dihapus, cuma ditandai `rejectedAt` supaya pembuat
                // bill melihat badge merah di daftar participant dan
                // re-assign manual -- lihat `respondToAssignment`.
                if expense.status == .pendingClaims, let ownParticipant, !ownParticipant.hasActed,
                   ownParticipant.rejectedAt == nil,
                   let assignedItems = assignedItemsSummary(expense: expense) {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Kamu di-assign untuk:")
                                .font(.subheadline.weight(.semibold))
                            ForEach(assignedItems.items) { item in
                                HStack {
                                    Text(item.name)
                                    Spacer()
                                    Text(IDRFormatter.string(from: item.totalPrice))
                                }
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                            LabeledContent("Total bagianmu", value: IDRFormatter.string(from: assignedItems.items.reduce(0) { $0 + $1.totalPrice }))
                                .font(.subheadline.weight(.semibold))
                            HStack {
                                Button("Accept") {
                                    Task { await model.respondToAssignment(participantID: assignedItems.participantID, decision: .accept) }
                                }
                                .buttonStyle(.borderedProminent)
                                Button("Reject", role: .destructive) {
                                    Task { await model.respondToAssignment(participantID: assignedItems.participantID, decision: .reject) }
                                }
                                .buttonStyle(.bordered)
                            }
                        }
                        .disabled(model.isMutating)
                    } footer: {
                        Text("Assignment ditentukan oleh pembuat bill. Kalau Reject, pembuat bill akan lihat statusmu ditandai dan perlu menyesuaikan ulang.")
                    }
                } else if expense.status == .pendingClaims, let ownParticipant, ownParticipant.rejectedAt != nil {
                    Section {
                        Text("Kamu sudah menolak assignment ini. Menunggu pembuat bill menyesuaikan ulang.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Section("Item") {
                    ForEach(expense.items) { item in
                        VStack(alignment: .leading) {
                            Text(item.name)
                            HStack {
                                Text("Qty \(item.quantity)")
                                Spacer()
                                Text(IDRFormatter.string(from: item.totalPrice))
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            if expense.status == .pendingClaims {
                                claimControls(item: item, participants: expense.participants)
                            } else {
                                Text(claimantNames(item: item, participants: expense.participants))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if expense.status == .pendingClaims, let ownParticipant, !ownParticipant.hasActed {
                    Section {
                        Button("Saya tidak pesan apa pun") {
                            Task { await model.markNoItems() }
                        }
                    } footer: {
                        Text("Tekan ini bila Anda tidak perlu mengklaim item apa pun.")
                    }
                }
                if !expense.settlements.isEmpty || !expense.adjustments.isEmpty {
                    Section("Settlement") {
                        ForEach(expense.settlements) { settlementRow($0, adjustment: false) }
                        ForEach(expense.adjustments) { settlementRow($0, adjustment: true) }
                    }
                }
                if expense.status == .final, !guestParticipants.isEmpty {
                    Section {
                        ForEach(guestParticipants, id: \.participantID) { participant in
                            Button("Buat link untuk \(participant.displayName)", systemImage: "link.badge.plus") {
                                Task { await model.createGuestReport(for: participant) }
                            }
                        }
                    } header: {
                        Text("Guest report")
                    } footer: {
                        Text("Link view-only berlaku 30 hari. Token hanya ditampilkan saat dibuat.")
                    }
                }
            }
            if let error = model.errorMessage {
                Text(error).foregroundStyle(.red)
            }
        }
        .overlay { if model.isLoading || model.isMutating { ProgressView() } }
        .navigationTitle(model.expense?.title ?? "Expense")
        .task { if model.expense == nil { await model.load() } }
        .refreshable { await model.load() }
        .sheet(item: $model.guestReportLink) { link in
            NavigationStack {
                Form {
                    LabeledContent("Guest", value: link.participantName)
                    LabeledContent("Berlaku sampai", value: link.expiresAt.formatted(date: .abbreviated, time: .shortened))
                    ShareLink(item: link.url) {
                        Label("Bagikan report", systemImage: "square.and.arrow.up")
                    }
                    Text(link.url.absoluteString)
                        .font(.caption)
                        .textSelection(.enabled)
                    Button("Cabut akses", role: .destructive) {
                        Task { await model.revokeGuestReport() }
                    }
                }
                .navigationTitle("Guest Report")
                .toolbar {
                    Button("Tutup") { model.guestReportLink = nil }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func settlementRow(_ settlement: Settlement, adjustment: Bool) -> some View {
        VStack(alignment: .leading) {
            Text(adjustment ? "Adjustment" : "Settlement")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack {
                Text(IDRFormatter.string(from: settlement.amount)).font(.headline)
                Spacer()
                Text(statusLabel(settlement.status)).font(.caption)
            }
            if let action = settlementAction(settlement) {
                Button(action.label) {
                    Task {
                        switch action.kind {
                        case .transfer: await model.markTransferred(settlement, adjustment: adjustment)
                        case .confirm: await model.confirmReceived(settlement, adjustment: adjustment)
                        }
                    }
                }
                .buttonStyle(.bordered)
                .disabled(model.isMutating)
            }
        }
    }

    private var ownParticipant: ExpenseParticipant? {
        guard let currentUserID else { return nil }
        return model.expense?.participants.first { $0.userID == currentUserID }
    }

    /// Item-item yang sudah di-assign (oleh siapa pun -- biasanya pembuat
    /// expense lewat form create) ke SAYA sendiri, dipakai banner konfirmasi
    /// di atas. `nil` kalau saya tidak punya assignment apa pun yang perlu
    /// dikonfirmasi (form create dari alur lama tanpa assignment, atau saya
    /// bukan participant expense ini).
    private func assignedItemsSummary(expense: ExpenseDetail) -> (participantID: UUID, items: [ExpenseItem])? {
        guard let ownParticipant else { return nil }
        let items = expense.items.filter { $0.claimantIDs.contains(ownParticipant.participantID) }
        guard !items.isEmpty else { return nil }
        return (ownParticipant.participantID, items)
    }

    private var guestParticipants: [ExpenseParticipant] {
        model.expense?.participants.filter { $0.kind == "guest" } ?? []
    }

    /// Tampilan assignment per item -- SEKARANG READ-ONLY untuk participant
    /// berakun selain guest: siapa makan apa sudah diputuskan pembuat bill
    /// di awal (lewat form create), bukan lagi ditoggle satu-satu di sini.
    /// Satu-satunya aksi yang tersisa di layar ini untuk participant
    /// berakun adalah banner Accept/Reject di atas (untuk SELURUH bagiannya
    /// sekaligus). Guest tetap bisa ditoggle langsung karena assignment ke
    /// guest berlaku seketika tanpa perlu konfirmasi apa pun.
    private func claimControls(item: ExpenseItem, participants: [ExpenseParticipant]) -> some View {
        ScrollView(.horizontal) {
            HStack {
                ForEach(participants, id: \.participantID) { participant in
                    let claimed = item.claimantIDs.contains(participant.participantID)
                    let canToggle = participant.kind == "guest"
                    if canToggle {
                        Button {
                            Task { await model.claim(itemID: item.id, participantID: participant.participantID) }
                        } label: {
                            Label(participant.displayName, systemImage: claimed ? "checkmark.circle.fill" : "circle")
                        }
                        .buttonStyle(.bordered)
                        .tint(claimed ? .green : nil)
                        .disabled(claimed || model.isMutating)
                    } else {
                        Label(participant.displayName, systemImage: claimed ? "checkmark.circle.fill" : "circle")
                            .font(.caption)
                            .foregroundStyle(claimed ? .green : .secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.quaternary, in: Capsule())
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private func claimantNames(item: ExpenseItem, participants: [ExpenseParticipant]) -> String {
        let names = participants.filter { item.claimantIDs.contains($0.participantID) }.map(\.displayName)
        return names.isEmpty ? "Belum diklaim" : "Diklaim: \(names.joined(separator: ", "))"
    }

    private enum SettlementActionKind { case transfer, confirm }
    private typealias SettlementAction = (kind: SettlementActionKind, label: String)

    private func settlementAction(_ settlement: Settlement) -> SettlementAction? {
        guard let expense = model.expense else { return nil }
        let from = expense.participants.first { $0.participantID == settlement.fromParticipantID }
        let to = expense.participants.first { $0.participantID == settlement.toParticipantID }
        switch settlement.status {
        case .pending where from?.kind == "guest" || from?.userID == currentUserID:
            return (.transfer, "Tandai sudah transfer")
        case .awaitingConfirmation where to?.kind == "guest" || to?.userID == currentUserID:
            return (.confirm, "Konfirmasi sudah diterima")
        default:
            return nil
        }
    }

    private func statusLabel(_ status: SettlementStatus) -> String {
        switch status {
        case .pending: "Menunggu transfer"
        case .awaitingConfirmation: "Menunggu konfirmasi"
        case .confirmed: "Diterima"
        }
    }
}
