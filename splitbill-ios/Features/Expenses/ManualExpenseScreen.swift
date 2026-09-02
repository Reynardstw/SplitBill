import SwiftUI
import PhotosUI
import VisionKit

struct ManualExpenseScreen: View {
    @State private var model: ManualExpenseViewModel
    @State private var showsScanner = false
    @State private var selectedPhotos: [PhotosPickerItem] = []
    @Environment(\.dismiss) private var dismiss
    let onCreated: @MainActor (ExpenseDetail) -> Void

    init(
        group: GroupDetail,
        client: any ExpenseClient,
        receiptImporter: any ReceiptImporter,
        onCreated: @escaping @MainActor (ExpenseDetail) -> Void
    ) {
        _model = State(initialValue: .init(group: group, client: client, receiptImporter: receiptImporter))
        self.onCreated = onCreated
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section("Expense") {
                    TextField("Judul", text: $model.title)
                    Picker("Pembayar", selection: $model.payerID) {
                        Text("Pilih").tag(UUID?.none)
                        ForEach(model.group.members) { participant in
                            Text(participant.displayName).tag(UUID?.some(participant.participantID))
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
                    ForEach(model.group.members) { participant in
                        Toggle(
                            participant.displayName,
                            isOn: Binding(
                                get: { model.selectedParticipantIDs.contains(participant.participantID) },
                                set: { selected in
                                    if selected {
                                        model.selectedParticipantIDs.insert(participant.participantID)
                                    } else {
                                        model.selectedParticipantIDs.remove(participant.participantID)
                                    }
                                }
                            )
                        )
                    }
                }

                Section("Item") {
                    ForEach($model.items) { $item in
                        VStack(alignment: .leading) {
                            TextField("Nama item", text: $item.name)
                            HStack {
                                Stepper("Qty \(item.quantity)", value: $item.quantity, in: 1...99)
                                TextField("Harga total", text: $item.price)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                            }
                        }
                    }
                    .onDelete(perform: model.removeItems)
                    Button("Tambah item", systemImage: "plus") { model.addItem() }
                }

                Section("Diskon dan biaya") {
                    Picker("Mode diskon", selection: $model.discountMode) {
                        ForEach(DiscountMode.allCases, id: \.self) { mode in
                            Text(label(for: mode)).tag(mode)
                        }
                    }
                    inputKindPicker("Input diskon", selection: $model.discountInputKind)
                    TextField(model.discountInputKind == .nominal ? "Diskon nominal" : "Diskon (%)", text: $model.discount)
                        .keyboardType(model.discountInputKind == .nominal ? .numberPad : .decimalPad)
                    if model.discountMode == .itemSpecific {
                        ForEach(model.items) { item in
                            Toggle(
                                item.name.isEmpty ? "Item belum dinamai" : item.name,
                                isOn: Binding(
                                    get: { model.selectedDiscountItemIDs.contains(item.id) },
                                    set: { selected in
                                        if selected {
                                            model.selectedDiscountItemIDs.insert(item.id)
                                        } else {
                                            model.selectedDiscountItemIDs.remove(item.id)
                                        }
                                    }
                                )
                            )
                        }
                    }
                    if model.discountMode == .manual {
                        ForEach(model.group.members.filter { model.selectedParticipantIDs.contains($0.participantID) }) { participant in
                            TextField(
                                "Diskon \(participant.displayName)",
                                text: Binding(
                                    get: { model.manualDiscountAmounts[participant.participantID] ?? "" },
                                    set: { model.manualDiscountAmounts[participant.participantID] = $0 }
                                )
                            )
                            .keyboardType(.numberPad)
                        }
                        LabeledContent("Total alokasi", value: IDRFormatter.string(from: model.manualDiscountTotal))
                    }
                    inputKindPicker("Input pajak", selection: $model.taxInputKind)
                    TextField(model.taxInputKind == .nominal ? "Pajak nominal" : "Pajak (%)", text: $model.tax)
                        .keyboardType(model.taxInputKind == .nominal ? .numberPad : .decimalPad)
                    Toggle("Pajak sudah termasuk total item", isOn: $model.taxIncluded)
                    inputKindPicker("Input service", selection: $model.serviceInputKind)
                    TextField(model.serviceInputKind == .nominal ? "Service nominal" : "Service (%)", text: $model.service)
                        .keyboardType(model.serviceInputKind == .nominal ? .numberPad : .decimalPad)
                    Toggle("Service sudah termasuk total item", isOn: $model.serviceIncluded)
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
        }
    }

    private func label(for mode: DiscountMode) -> String {
        switch mode {
        case .proportional: "Proporsional"
        case .equal: "Rata"
        case .itemSpecific: "Item tertentu"
        case .manual: "Manual"
        }
    }

    private func inputKindPicker(_ title: String, selection: Binding<FinancialInputKind>) -> some View {
        Picker(title, selection: selection) {
            Text("Nominal").tag(FinancialInputKind.nominal)
            Text("Persentase").tag(FinancialInputKind.percentage)
        }
        .pickerStyle(.segmented)
    }
}
