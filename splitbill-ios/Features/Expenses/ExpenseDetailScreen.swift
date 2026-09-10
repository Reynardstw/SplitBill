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
                Section("Summary") {
                    LabeledContent("Status", value: expense.status == .final ? "Final" : "Awaiting claims")
                    LabeledContent("Total", value: IDRFormatter.string(from: expense.declaredTotal))
                    LabeledContent("Financial version", value: String(expense.financialVersion))
                }

                if expense.status == .pendingClaims {
                    Section("Participant") {
                        ForEach(expense.participants, id: \.participantID) { participant in
                            HStack {
                                Text(participant.displayName)
                                Spacer()
                                if participant.kind == "guest" {
                                    Text("Guest").font(.caption).foregroundStyle(.secondary)
                                } else if participant.rejectedAt != nil {
                                    Label("Rejected", systemImage: "xmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(.red)
                                } else if participant.hasActed {
                                    Label("Accept", systemImage: "checkmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(.green)
                                } else {
                                    Text("Pending").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                if expense.status == .pendingClaims, let ownParticipant, !ownParticipant.hasActed,
                   ownParticipant.rejectedAt == nil,
                   let assignedItems = assignedItemsSummary(expense: expense) {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            if assignedItems.items.isEmpty {
                                Text("Nothing is assigned to you")
                                    .font(.subheadline.weight(.semibold))
                                Text("Accept to confirm you owe nothing, or Reject if this looks wrong.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("You're assigned to:")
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
                                LabeledContent("Your total share", value: IDRFormatter.string(from: assignedItems.items.reduce(0) { $0 + $1.totalPrice }))
                                    .font(.subheadline.weight(.semibold))
                            }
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
                        Text("The assignment was set by the bill creator. If you Reject, the bill creator will see your status flagged and will need to adjust it.")
                    }
                } else if expense.status == .pendingClaims, let ownParticipant, ownParticipant.rejectedAt != nil {
                    Section {
                        Text("You've rejected this assignment. Waiting for the bill creator to adjust it.")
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
                if !expense.settlements.isEmpty || !expense.adjustments.isEmpty {
                    Section("Settlement") {
                        ForEach(expense.settlements) { settlementRow($0, adjustment: false) }
                        ForEach(expense.adjustments) { settlementRow($0, adjustment: true) }
                    }
                }
                if expense.status == .final, !guestParticipants.isEmpty {
                    Section {
                        ForEach(guestParticipants, id: \.participantID) { participant in
                            Button("Create link for \(participant.displayName)", systemImage: "link.badge.plus") {
                                Task { await model.createGuestReport(for: participant) }
                            }
                        }
                    } header: {
                        Text("Guest report")
                    } footer: {
                        Text("The view-only link is valid for 30 days. The token is only shown when created.")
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
                    LabeledContent("Valid until", value: link.expiresAt.formatted(date: .abbreviated, time: .shortened))
                    ShareLink(item: link.url) {
                        Label("Share report", systemImage: "square.and.arrow.up")
                    }
                    Text(link.url.absoluteString)
                        .font(.caption)
                        .textSelection(.enabled)
                    Button("Revoke Access", role: .destructive) {
                        Task { await model.revokeGuestReport() }
                    }
                }
                .navigationTitle("Guest Report")
                .toolbar {
                    Button("Close") { model.guestReportLink = nil }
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

    private func assignedItemsSummary(expense: ExpenseDetail) -> (participantID: UUID, items: [ExpenseItem])? {
        guard let ownParticipant else { return nil }
        // Item kosong tetap dikembalikan: peserta yang tidak kebagian item pun
        // wajib menekan Accept/Reject, karena bill baru final setelah semua
        // pemilik akun bertindak.
        let items = expense.items.filter { $0.claimantIDs.contains(ownParticipant.participantID) }
        return (ownParticipant.participantID, items)
    }

    private var guestParticipants: [ExpenseParticipant] {
        model.expense?.participants.filter { $0.kind == "guest" } ?? []
    }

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
        return names.isEmpty ? "Not claimed" : "Claimed by: \(names.joined(separator: ", "))"
    }

    private enum SettlementActionKind { case transfer, confirm }
    private typealias SettlementAction = (kind: SettlementActionKind, label: String)

    private func settlementAction(_ settlement: Settlement) -> SettlementAction? {
        guard let expense = model.expense else { return nil }
        let from = expense.participants.first { $0.participantID == settlement.fromParticipantID }
        let to = expense.participants.first { $0.participantID == settlement.toParticipantID }
        switch settlement.status {
        case .pending where from?.kind == "guest" || from?.userID == currentUserID:
            return (.transfer, "Mark as transferred")
        case .awaitingConfirmation where to?.kind == "guest" || to?.userID == currentUserID:
            return (.confirm, "Confirm received")
        default:
            return nil
        }
    }

    private func statusLabel(_ status: SettlementStatus) -> String {
        switch status {
        case .pending: "Awaiting transfer"
        case .awaitingConfirmation: "Awaiting confirmation"
        case .confirmed: "Received"
        }
    }
}
