import SwiftUI
import PhotosUI
import VisionKit

struct ManualExpenseScreen: View {
    @State private var model: ManualExpenseViewModel
    @State private var showsScanner = false
    @State private var selectedPhotos: [PhotosPickerItem] = []
    @Environment(\.dismiss) private var dismiss
    let onCreated: @MainActor (ExpenseDetail) -> Void

    /// Diisi hanya kalau layar ini tahap kedua dari sebuah alur. HIG melarang
    /// Back dan Cancel muncul bersamaan di sisi kiri, jadi kehadiran closure ini
    /// yang menentukan mana yang dipakai.
    let onBack: (@MainActor () -> Void)?


    init(
        group: GroupDetail,
        client: any ExpenseClient,
        receiptImporter: any ReceiptImporter,
        draftTitle: String = "",
        draftItems: [ManualExpenseViewModel.ItemDraft]? = nil,
        onCreated: @escaping @MainActor (ExpenseDetail) -> Void
    ) {
        _model = State(initialValue: .init(
            group: group,
            client: client,
            receiptImporter: receiptImporter,
            draftTitle: draftTitle,
            draftItems: draftItems
        ))
        self.onBack = nil
        self.onCreated = onCreated
    }

    /// Bill lepas. Peserta sudah punya participant ID asli, jadi layar ini sama
    /// persis dengan versi grup -- hanya sumber pesertanya yang berbeda.
    init(
        participants: [GroupParticipant],
        pendingGuests: [NewGuestParticipantRequest],
        client: any ExpenseClient,
        receiptImporter: any ReceiptImporter,
        onBack: (@MainActor () -> Void)? = nil,
        onCreated: @escaping @MainActor (ExpenseDetail) -> Void
    ) {
        _model = State(initialValue: .init(
            participants: participants,
            pendingGuests: pendingGuests,
            client: client,
            receiptImporter: receiptImporter
        ))
        self.onBack = onBack
        self.onCreated = onCreated
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section("Expense") {
                    TextField("Title", text: $model.title)

                    Picker("Paid by (who covered it first)", selection: $model.payerID) {
                        Text("Select").tag(UUID?.none)
                        ForEach(model.participants) { participant in
                            Text(participant.displayName).tag(UUID?.some(participant.participantID))
                        }
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 72))], spacing: 12) {
                        ForEach(model.participants) { participant in
                            ParticipantAvatarButton(
                                name: participant.displayName,
                                isGuest: participant.kind == "guest",
                                isSelected: model.selectedParticipantIDs.contains(participant.participantID)
                            ) {
                                if model.selectedParticipantIDs.contains(participant.participantID) {
                                    model.selectedParticipantIDs.remove(participant.participantID)
                                } else {
                                    model.selectedParticipantIDs.insert(participant.participantID)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)

                    Button("Scan Receipt", systemImage: "doc.viewfinder") {
                        if let error = DocumentScannerView.availabilityError {
                            model.setError(error.localizedDescription)
                        } else {
                            showsScanner = true
                        }
                    }
                    PhotosPicker(selection: $selectedPhotos, maxSelectionCount: 8, matching: .images) {
                        Label("Choose Receipt Photo", systemImage: "photo.on.rectangle")
                    }
                }

                Section {
                    ForEach($model.items) { $item in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                TextField("Item name", text: $item.name)
                                Button {
                                    model.removeItem(id: item.id)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 20))
                                        .foregroundStyle(.secondary)
                                }
                                // Tanpa .borderless, seluruh baris ikut jadi area tap.
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Remove item")
                            }
                            HStack {
                                Stepper("x \(item.quantity)", value: $item.quantity, in: 1...99)
                                TextField("Total price", text: $item.price)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                            }

                            Divider()
                            assignmentRow(
                                item: $item,
                                members: model.participants.filter { model.selectedParticipantIDs.contains($0.participantID) }
                            )
                        }
                    }
                    .onDelete(perform: model.removeItems)
                    Button("Add Item", systemImage: "plus") { model.addItem() }
                } header: {
                    Text("Item")
                } footer: {
                    Text("Assign who covers each item directly here. Participants with an account will get a notification with this assignment and can Accept/Reject -- guests take effect immediately without confirmation.")
                }

                Section("Discount and Fees") {

                    chargeRow("Discount", text: $model.discount)
                    chargeRow("Tax", text: $model.tax)
                    chargeRow("Service", text: $model.service)
                }

                Section("Summary") {
                    LabeledContent("Subtotal", value: IDRFormatter.string(from: model.subtotal))
                    LabeledContent("Total", value: IDRFormatter.string(from: model.declaredTotal))
                    Text("The backend will recalculate the entire split before finalizing.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if model.receiptNeedsConfirmation {
                    Section("Review OCR") {
                        if model.receiptReviewLines.isEmpty {
                            Text("No low-confidence lines. Still double-check items and amounts before confirming.")
                                .font(.caption)
                        } else {
                            ForEach(model.receiptReviewLines) { line in
                                Label(line.text, systemImage: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)
                            }
                        }
                        Button("I've checked the receipt results", systemImage: "checkmark.seal") {
                            model.confirmReceiptReview()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }

                if let error = model.errorMessage {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Manual Expense")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if let onBack {
                        Button("Back", systemImage: "chevron.backward") { onBack() }
                    } else {
                        Button("Cancel") { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        Task {
                            if let expense = await model.create() {
                                onCreated(expense)
                            }
                        }
                    }
                    .disabled(!model.canSubmit || model.isImportingReceipt)
                }
            }
            .interactiveDismissDisabled(model.isLoading || model.isImportingReceipt)
            .overlay { if model.isImportingReceipt { ProgressView("Reading receipt…") } }
            .fullScreenCover(isPresented: $showsScanner) {
                DocumentScannerView(
                    onComplete: { pages in
                        showsScanner = false
                        Task { await model.importReceipt(pages: pages) }
                    },
                    onCancel: { showsScanner = false },
                    onFailure: { error in
                        showsScanner = false
                        model.setError(error.localizedDescription)
                    }
                )
                .ignoresSafeArea()
            }
            .onChange(of: selectedPhotos) { _, photos in
                guard !photos.isEmpty else { return }
                Task {
                    var pages: [Data] = []
                    for photo in photos {
                        if let data = try? await photo.loadTransferable(type: Data.self) { pages.append(data) }
                    }
                    selectedPhotos = []
                    await model.importReceipt(pages: pages)
                }
            }
        }
    }

    private func assignmentRow(item: Binding<ManualExpenseViewModel.ItemDraft>, members: [GroupParticipant]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Covered by:")
                .font(.caption)
                .foregroundStyle(.secondary)
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    Button("All") {
                        item.wrappedValue.assignedParticipantIDs = Set(members.map(\.participantID))
                    }
                    .buttonStyle(.bordered)
                    .font(.caption)

                    ForEach(members) { participant in
                        let isAssigned = item.wrappedValue.assignedParticipantIDs.contains(participant.participantID)
                        Button {
                            if isAssigned {
                                item.wrappedValue.assignedParticipantIDs.remove(participant.participantID)
                            } else {
                                item.wrappedValue.assignedParticipantIDs.insert(participant.participantID)
                            }
                        } label: {
                            Label(participant.displayName, systemImage: isAssigned ? "checkmark.circle.fill" : "circle")
                        }
                        .buttonStyle(.bordered)
                        .tint(isAssigned ? .accentColor : nil)
                        .font(.caption)
                    }
                }
            }
            .scrollIndicators(.hidden)
            if item.wrappedValue.assignedParticipantIDs.isEmpty {
                Text("No one assigned to this item yet")
                    .font(.caption2)
                    .foregroundStyle(.red)
            } else if members.contains(where: { $0.kind != "guest" && item.wrappedValue.assignedParticipantIDs.contains($0.participantID) }) {
                Text("Participants with an account will get a notification to Accept/Reject before it's final")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    private func chargeRow(_ title: String, text: Binding<String>) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField("Rp0", text: currencyBinding(text))
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .foregroundStyle(.secondary)
        }
    }

    private func currencyBinding(_ text: Binding<String>) -> Binding<String> {
        Binding(
            get: {
                guard let amount = IDRFormatter.amount(from: text.wrappedValue) else { return "" }
                return IDRFormatter.string(from: amount)
            },
            set: { newValue in
                text.wrappedValue = newValue.filter(\.isNumber)
            }
        )
    }
}
