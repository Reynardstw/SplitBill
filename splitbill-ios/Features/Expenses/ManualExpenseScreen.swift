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

    /// `nil` saat dibuka dari `GroupDetailScreen` (grup sudah pasti ada, tombol
    /// "Add Participant" tidak relevan). Terisi saat dibuka dari `HomeScreen`
    /// (alur tombol "+"), dipakai untuk membuka `AdHocParticipantPickerSheet`
    /// sebagai sheet SUSULAN — muncul setelah user menekan tombol, bukan
    /// bersamaan dengan sheet ini, jadi tidak melanggar batasan "single
    /// sheet" SwiftUI. Sheet itu HANYA menghasilkan draft lokal
    /// (`AdHocParticipantDraft`) — `model` (`ManualExpenseViewModel`) yang
    /// nanti membuat grup beneran di server saat `create()` dipanggil.
    let adHocPicker: AdHocParticipantPickerViewModel?

    /// Dipakai `GroupDetailScreen` — grup sudah pasti ada sejak layar dibuka.
    /// Perilaku tidak berubah dari sebelumnya.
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

    /// Dipakai `HomeScreen` (alur tombol "+") — form dibuka SEBELUM grup ada.
    /// Section "Participant" menampilkan tombol "Add Participant" yang
    /// membuka `AdHocParticipantPickerSheet` (pilih grup existing, friend,
    /// dan/atau guest baru). `groupClient` diteruskan ke `ManualExpenseViewModel`
    /// karena dia sendiri yang membuat grup ad-hoc saat submit — bukan sheet
    /// ini — lihat `AdHocParticipantDraft`.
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
                    // Payer ditentukan di sini, di awal -- ini keputusan
                    // SEKALI per bill (siapa nalangin duluan), beda dari
                    // assign per-item yang keputusannya diulang tiap item
                    // (lihat section "Item" di bawah).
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
                        ForEach(group.members) { participant in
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
                                Stepper("Qty \(item.quantity)", value: $item.quantity, in: 1...99)
                                TextField("Harga total", text: $item.price)
                                    .keyboardType(.numberPad)
                                    .multilineTextAlignment(.trailing)
                            }
                            // Assign "siapa nanggung item ini" LANGSUNG di
                            // baris item yang sama -- selesai isi 1 item,
                            // assignment-nya juga selesai di situ juga,
                            // bukan diulang lagi di section terpisah setelah
                            // semua item selesai diisi. Cuma tampil kalau
                            // grup sudah pasti ada (participantID sudah
                            // nyata); alur ad-hoc dari Home menentukan ini
                            // nanti setelah grup benar-benar terbentuk.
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
                        ForEach((model.group?.members ?? []).filter { model.selectedParticipantIDs.contains($0.participantID) }) { participant in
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

    /// Toggle "siapa makan item ini" per member grup. Member BERAKUN
    /// (`kind != "guest"`) ditandai kecil karena assignment ke mereka baru
    /// FINAL setelah mereka sendiri konfirmasi di layar detail expense --
    /// backend sengaja tidak izinkan pembuat expense sepihak "menganggap
    /// selesai" assignment orang lain yang punya akun. Member guest langsung
    /// berlaku begitu dicentang di sini.
    /// Satu baris per item di section "Pembayaran": nama+harga item sebagai
    /// judul, lalu chip toggle SEMUA participant langsung kelihatan (bukan
    /// disembunyikan di balik DisclosureGroup yang harus di-tap-buka
    /// satu-satu) -- kasus paling umum ("semua orang makan item ini")
    /// tinggal 1 tap tombol "Semua", bukan centang manual satu-satu.
    /// Chip assign "siapa nanggung item ini" -- dipasang LANGSUNG di bawah
    /// field nama/qty/harga item yang sama (lihat pemanggilnya di section
    /// "Item"), bukan header nama item lagi di sini karena nama/harganya
    /// sudah kelihatan persis di atasnya.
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
}
