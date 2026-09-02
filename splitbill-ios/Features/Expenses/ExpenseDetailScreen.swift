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

    private var guestParticipants: [ExpenseParticipant] {
        model.expense?.participants.filter { $0.kind == "guest" } ?? []
    }

    private func claimControls(item: ExpenseItem, participants: [ExpenseParticipant]) -> some View {
        ScrollView(.horizontal) {
            HStack {
                ForEach(participants, id: \.participantID) { participant in
                    let claimed = item.claimantIDs.contains(participant.participantID)
                    let canClaim = participant.kind == "guest" || participant.userID == currentUserID
                    Button {
                        Task { await model.claim(itemID: item.id, participantID: participant.participantID) }
                    } label: {
                        Label(participant.displayName, systemImage: claimed ? "checkmark.circle.fill" : "circle")
                    }
                    .buttonStyle(.bordered)
                    .tint(claimed ? .green : nil)
                    .disabled(claimed || !canClaim || model.isMutating)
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
