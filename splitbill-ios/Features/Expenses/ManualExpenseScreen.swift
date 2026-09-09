import SwiftUI
import PhotosUI
import VisionKit

struct ManualExpenseScreen: View {
    @State private var model: ManualExpenseViewModel
    @State private var showsScanner = false
    @State private var selectedPhotos: [PhotosPickerItem] = []
    @State private var showsGroupPicker = false
    @Environment(\.dismiss) private var dismiss
    let onCreated: @MainActor (ExpenseDetail) -> Void

    let adHocPicker: AdHocParticipantPickerViewModel?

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
        self.adHocPicker = nil
        self.onCreated = onCreated
    }

    init(
        client: any ExpenseClient,
        receiptImporter: any ReceiptImporter,
        groupClient: any GroupClient,
        adHocPicker: AdHocParticipantPickerViewModel,
        onCreated: @escaping @MainActor (ExpenseDetail) -> Void
    ) {
        _model = State(initialValue: .init(client: client, receiptImporter: receiptImporter, groupClient: groupClient))
        self.adHocPicker = adHocPicker
        self.onCreated = onCreated
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section("Expense") {
                    TextField("Judul", text: $model.title)

                    if let group = model.group {
                        Picker("Pembayar (siapa nalangin duluan)", selection: $model.payerID) {
                            Text("Pilih").tag(UUID?.none)
                            ForEach(group.members) { participant in
                                Text(participant.displayName).tag(UUID?.some(participant.participantID))
                            }
                        }
                    }
                    Button("Scan struk", systemImage: "doc.viewfinder") {
                        if let error = DocumentScannerView.availabilityError {
                            model.setError(error.localizedDescription)
                        } else {
                            showsScanner = true
                        }
                    }
                    PhotosPicker(selection: $selectedPhotos, maxSelectionCount: 8, matching: .images) {
                        Label("Pilih foto struk", systemImage: "photo.on.rectangle")
                    }
                }

                Section("Participant") {
                    if let group = model.group {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 72))], spacing: 12) {
                            ForEach(group.members) { participant in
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
                    } else if adHocPicker != nil {
                        if model.adHocDraftPreviewNames.isEmpty {
                            Button {
                                showsGroupPicker = true
                            } label: {
                                Label("Add Participant", systemImage: "person.badge.plus")
                            }
                            Text("Pilih grup, friend, atau tambah guest baru untuk bill ini. Grup baru untuk bill ini baru benar-benar dibuat saat kamu menekan \"Buat\".")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(model.adHocDraftPreviewNames, id: \.self) { name in
                                Text(name)
                            }
                            Button("Ganti participant", systemImage: "arrow.triangle.2.circlepath") {
                                showsGroupPicker = true
                            }
                        }
                    }
                }

                Section {
                    ForEach($model.items) { $item in
                        VStack(alignment: .leading, spacing: 8) {
                            TextField("Nama item", text: $item.name)
                            HStack {
                                Stepper("x \(item.quantity)", value: $item.quantity, in: 1...99)
                                TextField("Harga total", text: $item.price)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                            }

                            if let group = model.group {
                                Divider()
                                assignmentRow(item: $item, members: group.members.filter { model.selectedParticipantIDs.contains($0.participantID) })
                            }
                        }
                    }
                    .onDelete(perform: model.removeItems)
                    Button("Tambah item", systemImage: "plus") { model.addItem() }
                } header: {
                    Text("Item")
                } footer: {
                    if model.group != nil {
                        Text("Tentukan siapa menanggung tiap item langsung di sini. Participant berakun akan menerima notifikasi berisi assignment ini dan tinggal Accept/Reject -- guest langsung berlaku tanpa konfirmasi.")
                    }
                }

                Section("Diskon dan biaya") {

                    chargeRow("Diskon", text: $model.discount)
                    chargeRow("Pajak", text: $model.tax)
                    chargeRow("Service", text: $model.service)
                }

                Section("Ringkasan") {
                    LabeledContent("Subtotal", value: IDRFormatter.string(from: model.subtotal))
                    LabeledContent("Total", value: IDRFormatter.string(from: model.declaredTotal))
                    Text("Backend akan menghitung ulang seluruh pembagian sebelum finalisasi.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if model.receiptNeedsConfirmation {
                    Section("Review OCR") {
                        if model.receiptReviewLines.isEmpty {
                            Text("Tidak ada baris ber-confidence rendah. Tetap periksa item dan nominal sebelum konfirmasi.")
                                .font(.caption)
                        } else {
                            ForEach(model.receiptReviewLines) { line in
                                Label(line.text, systemImage: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)
                            }
                        }
                        Button("Hasil struk sudah saya periksa", systemImage: "checkmark.seal") {
                            model.confirmReceiptReview()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }

                if let error = model.errorMessage {
                    Section { Text(error).foregroundStyle(.red) }
                }
            }
            .navigationTitle("Expense Manual")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Batal") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Buat") {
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
            .overlay { if model.isImportingReceipt { ProgressView("Membaca struk…") } }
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
            .sheet(isPresented: $showsGroupPicker) {
                if let adHocPicker {
                    AdHocParticipantPickerSheet(
                        model: adHocPicker,
                        onDone: { draft, previewNames in
                            model.setAdHocDraft(draft, previewNames: previewNames)
                        }
                    )
                }
            }
        }
    }

    private func assignmentRow(item: Binding<ManualExpenseViewModel.ItemDraft>, members: [GroupParticipant]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Ditanggung:")
                .font(.caption)
                .foregroundStyle(.secondary)
            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    Button("Semua") {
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
                Text("Belum ada yang ditugaskan ke item ini")
                    .font(.caption2)
                    .foregroundStyle(.red)
            } else if members.contains(where: { $0.kind != "guest" && item.wrappedValue.assignedParticipantIDs.contains($0.participantID) }) {
                Text("Participant berakun akan menerima notifikasi untuk Accept/Reject sebelum final")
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
