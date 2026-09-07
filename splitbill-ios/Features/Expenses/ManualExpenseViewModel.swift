import Foundation
import Observation

/// Draft pilihan participant dari `AdHocParticipantPickerSheet` — sengaja
/// TIDAK menyentuh server sama sekali sampai expense benar-benar disubmit.
/// Menyimpan grup existing yang dicentang (by id, member-nya ditarik saat
/// finalize), friend yang dicentang (by email, dipakai `addMember`), dan
/// guest baru (nama bebas, dipakai `addGuest`). Kalau grup baru batal
/// dibuat (user membatalkan expense), tidak ada sampah apapun di server
/// karena belum pernah ada request yang dikirim untuk draft ini.
struct AdHocParticipantDraft: Equatable {
    var groupIDs: Set<UUID> = []
    var friendEmails: Set<String> = []
    var guestNames: [String] = []

    var isEmpty: Bool {
        groupIDs.isEmpty && friendEmails.isEmpty && guestNames.isEmpty
    }
}

@MainActor
@Observable
final class ManualExpenseViewModel {
    struct ItemDraft: Identifiable, Equatable {
        let id: UUID
        var name: String
        var quantity: Int
        var price: String
        /// Siapa aja (dari `group.members`) yang di-assign makan/pesan item
        /// ini, ditentukan LANGSUNG oleh pembuat expense di form ini --
        /// bukan nunggu tiap orang klaim satu-satu belakangan. Cuma valid
        /// dipakai kalau `group != nil` (grup existing, participantID sudah
        /// pasti ada) -- lihat `itemAssignmentsAreValid`. Dikirim ke server
        /// lewat `ExpenseClient.claim(itemID:participantID:)` satu-satu
        /// SETELAH expense berhasil dibuat (item baru punya `id` beneran
        /// setelah itu), bukan bagian dari `CreateExpenseRequest`.
        var assignedParticipantIDs: Set<UUID> = []

        init(id: UUID = UUID(), name: String = "", quantity: Int = 1, price: String = "", assignedParticipantIDs: Set<UUID> = []) {
            self.id = id
            self.name = name
            self.quantity = quantity
            self.price = price
            self.assignedParticipantIDs = assignedParticipantIDs
        }
    }

    /// `nil` berarti belum ada grup terpilih — kondisi ini hanya terjadi saat
    /// layar dibuka dari alur Home (`NewBillFlowScreen`) sebelum grup
    /// benar-benar dibuat. Dipakai `GroupDetailScreen` selalu langsung terisi
    /// lewat `init(group:...)` di bawah, jadi perilaku lama tidak berubah.
    private(set) var group: GroupDetail?
    /// Draft dari `AdHocParticipantPickerSheet`, diisi lewat `setAdHocDraft(_:)`.
    /// Baru "dicairkan" jadi `GroupDetail` beneran (createGroup + addMember +
    /// addGuest) di dalam `create()`, sesaat sebelum expense-nya sendiri
    /// disubmit — bukan begitu sheet ditutup.
    private(set) var adHocDraft: AdHocParticipantDraft?
    /// Nama-nama yang bakal jadi participant kalau draft ini di-finalize,
    /// dipakai section Participant buat preview sebelum grup beneran ada.
    /// Diisi bareng `setAdHocDraft(_:)` karena view model ini sendiri tidak
    /// tahu cara resolve `groupIDs`/`friendEmails` jadi nama (itu tanggung
    /// jawab `AdHocParticipantPickerViewModel`).
    private(set) var adHocDraftPreviewNames: [String] = []
    var title = ""
    var payerID: UUID?
    var selectedParticipantIDs: Set<UUID>
    var items: [ItemDraft] = [.init()]
    var discountMode: DiscountMode = .proportional
    var discountInputKind: FinancialInputKind = .nominal
    var discount = ""
    var selectedDiscountItemIDs: Set<UUID> = []
    var manualDiscountAmounts: [UUID: String] = [:]
    var taxInputKind: FinancialInputKind = .nominal
    var taxIncluded = false
    var tax = ""
    var serviceInputKind: FinancialInputKind = .nominal
    var serviceIncluded = false
    var service = ""
    private(set) var isLoading = false
    private(set) var isImportingReceipt = false
    private(set) var receiptNeedsConfirmation = false
    private(set) var receiptReviewLines: [ReceiptTextLine] = []
    private(set) var errorMessage: String?

    private let client: any ExpenseClient
    private let receiptImporter: any ReceiptImporter
    /// Hanya terisi lewat init tanpa grup (alur Home) — dipakai `create()`
    /// buat "mencairkan" `adHocDraft` jadi `GroupDetail` beneran sesaat
    /// sebelum expense disubmit. `nil` di alur `GroupDetailScreen` karena
    /// di sana grup sudah pasti ada sejak awal, tidak pernah butuh ini.
    private let groupClient: (any GroupClient)?

    /// Dipakai `GroupDetailScreen` — grup selalu sudah ada sejak awal.
    /// Perilaku tidak berubah dari sebelumnya.
    init(
        group: GroupDetail,
        client: any ExpenseClient,
        receiptImporter: any ReceiptImporter,
        draftTitle: String = "",
        draftItems: [ItemDraft]? = nil
    ) {
        self.group = group
        self.client = client
        self.receiptImporter = receiptImporter
        self.groupClient = nil
        let participantIDs = Set(group.members.map(\.participantID))
        self.selectedParticipantIDs = participantIDs
        self.payerID = group.members.first?.participantID
        // `draftTitle`/`draftItems` dipakai saat layar ini dibuka lanjutan dari
        // NewBillFlowScreen (alur dari tombol "+" Home): judul & item yang
        // sudah diisi user sebelum memilih grup dibawa masuk supaya tidak
        // perlu diketik ulang. Default kosong = perilaku lama, tidak berubah
        // untuk pemanggilan dari GroupDetailScreen.
        if !draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            self.title = draftTitle
        }
        if let draftItems, !draftItems.isEmpty {
            self.items = draftItems
        }
    }

    /// Dipakai `NewBillFlowScreen` (alur Home) — form dibuka SEBELUM grup
    /// ada. Section Participant kosong sampai `setAdHocDraft(_:previewNames:)`
    /// dipanggil dari `AdHocParticipantPickerSheet`; grup beneran baru dibuat
    /// di dalam `create()`, bukan saat draft ini di-set.
    init(client: any ExpenseClient, receiptImporter: any ReceiptImporter, groupClient: any GroupClient) {
        self.group = nil
        self.client = client
        self.receiptImporter = receiptImporter
        self.groupClient = groupClient
        self.selectedParticipantIDs = []
        self.payerID = nil
    }

    /// Mengisi grup langsung — dipakai satu-satunya oleh `finalizeAdHocGroupIfNeeded()`
    /// di bawah setelah grup ad-hoc selesai dibuat di server.
    func setGroup(_ newGroup: GroupDetail) {
        group = newGroup
        selectedParticipantIDs = Set(newGroup.members.map(\.participantID))
        payerID = newGroup.members.first?.participantID
    }

    /// Dipanggil `AdHocParticipantPickerSheet` saat user menekan "Selesai".
    /// Sengaja TIDAK ada request ke server di sini — cuma menyimpan pilihan
    /// user secara lokal. `previewNames` dipakai section Participant supaya
    /// user tetap lihat siapa saja yang bakal ikut, walau `GroupDetail`
    /// asli belum ada.
    func setAdHocDraft(_ draft: AdHocParticipantDraft, previewNames: [String]) {
        adHocDraft = draft
        adHocDraftPreviewNames = previewNames
    }

    /// "Mencairkan" `adHocDraft` jadi `GroupDetail` beneran: createGroup lalu
    /// addMember/addGuest satu-satu, baru fetch detail lengkap dan panggil
    /// `setGroup(_:)`. Dipanggil sekali di awal `create()`, sesaat sebelum
    /// expense-nya sendiri disubmit — kalau user batal sebelum sampai sini,
    /// tidak ada satupun request yang terkirim untuk draft ini.
    private func finalizeAdHocGroupIfNeeded() async -> Bool {
        guard group == nil else { return true }
        guard let draft = adHocDraft, !draft.isEmpty, let groupClient else {
            errorMessage = "Pilih participant dulu sebelum membuat bill."
            return false
        }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let groupName = trimmedTitle.isEmpty ? "Bill Pribadi" : "Bill: \(trimmedTitle)"
        do {
            let newGroup = try await groupClient.createGroup(name: groupName)
            var addedEmails: Set<String> = []
            var addedGuestNames: Set<String> = []
            for groupID in draft.groupIDs {
                let detail = try await groupClient.group(id: groupID)
                for member in detail.members {
                    if let email = member.user?.email {
                        let key = email.lowercased()
                        guard !addedEmails.contains(key) else { continue }
                        addedEmails.insert(key)
                        _ = try await groupClient.addMember(groupID: newGroup.id, email: email)
                    } else if let guestName = member.guestName, !addedGuestNames.contains(guestName) {
                        addedGuestNames.insert(guestName)
                        _ = try await groupClient.addGuest(groupID: newGroup.id, name: guestName)
                    }
                }
            }
            for email in draft.friendEmails {
                let key = email.lowercased()
                guard !addedEmails.contains(key) else { continue }
                addedEmails.insert(key)
                _ = try await groupClient.addMember(groupID: newGroup.id, email: email)
            }
            for guestName in draft.guestNames where !addedGuestNames.contains(guestName) {
                addedGuestNames.insert(guestName)
                _ = try await groupClient.addGuest(groupID: newGroup.id, name: guestName)
            }
            let finalGroup = try await groupClient.group(id: newGroup.id)
            setGroup(finalGroup)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    var subtotal: Int64 {
        items.reduce(0) { partial, item in
            let value = IDRFormatter.amount(from: item.price) ?? 0
            let (sum, overflow) = partial.addingReportingOverflow(value)
            return overflow ? Int64.max : sum
        }
    }

    var declaredTotal: Int64 {
        let discountAmount = resolvedDiscountAmount
        let afterDiscount = max(0, subtotal - discountAmount)
        let taxAmount = taxIncluded ? 0 : resolvedChargeAmount(tax, kind: taxInputKind, base: afterDiscount)
        let serviceAmount = serviceIncluded ? 0 : resolvedChargeAmount(service, kind: serviceInputKind, base: afterDiscount)
        let (withTax, taxOverflow) = afterDiscount.addingReportingOverflow(taxAmount)
        let (total, serviceOverflow) = withTax.addingReportingOverflow(serviceAmount)
        return taxOverflow || serviceOverflow ? Int64.max : total
    }

    /// Participant tervalidasi kalau grup sudah ada (payer + selection dari
    /// member asli) ATAU draft ad-hoc sudah punya minimal satu pilihan
    /// (grup belum dibuat — payer & pembagian baru bisa ditentukan setelah
    /// `finalizeAdHocGroupIfNeeded()` jalan di `create()`).
    private var participantsAreValid: Bool {
        if group != nil {
            return payerID != nil &&
                payerID.map(selectedParticipantIDs.contains) == true &&
                !selectedParticipantIDs.isEmpty
        }
        return adHocDraft?.isEmpty == false
    }

    /// Assign per-item HANYA wajib kalau grup sudah pasti ada (dibuka dari
    /// `GroupDetailScreen`) -- participantID-nya sudah nyata, bisa dipakai
    /// validasi. Alur ad-hoc dari Home (grup ad-hoc baru, member/guest
    /// belum py participantID sampai `create()` benar-benar submit) TIDAK
    /// divalidasi di sini -- assignment untuk kasus itu tetap lewat flow
    /// lama (klaim satu-satu belakangan di `ExpenseDetailScreen`), karena
    /// gak ada participantID nyata buat diikat ke toggle assignment di form
    /// ini selagi masih draft.
    private var itemAssignmentsAreValid: Bool {
        guard group != nil else { return true }
        return items.allSatisfy { !$0.assignedParticipantIDs.isEmpty }
    }

    var canSubmit: Bool {
        participantsAreValid &&
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !items.isEmpty &&
        items.allSatisfy { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && IDRFormatter.amount(from: $0.price) != nil } &&
        itemAssignmentsAreValid &&
        declaredTotal != Int64.max && financialInputsAreValid && discountConfigurationIsValid &&
        !isLoading && !receiptNeedsConfirmation
    }

    var manualDiscountTotal: Int64 {
        manualDiscountAmounts.values.reduce(0) { partial, value in
            let amount = IDRFormatter.amount(from: value) ?? 0
            let (sum, overflow) = partial.addingReportingOverflow(amount)
            return overflow ? Int64.max : sum
        }
    }

    var discountConfigurationIsValid: Bool {
        let amount = resolvedDiscountAmount
        guard amount <= subtotal else { return false }
        guard amount > 0 else { return true }
        switch discountMode {
        case .proportional, .equal:
            return true
        case .itemSpecific:
            return !selectedDiscountItemIDs.isEmpty
        case .manual:
            return manualDiscountTotal == amount
        }
    }

    private var financialInputsAreValid: Bool {
        inputIsValid(discount, kind: discountInputKind) &&
        inputIsValid(tax, kind: taxInputKind) &&
        inputIsValid(service, kind: serviceInputKind)
    }

    private func inputIsValid(_ input: String, kind: FinancialInputKind) -> Bool {
        if input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        switch kind {
        case .nominal: return IDRFormatter.amount(from: input) != nil
        case .percentage: return IDRFormatter.basisPoints(from: input) != nil
        }
    }

    private var resolvedDiscountAmount: Int64 {
        resolvedChargeAmount(discount, kind: discountInputKind, base: subtotal)
    }

    private func resolvedChargeAmount(_ input: String, kind: FinancialInputKind, base: Int64) -> Int64 {
        switch kind {
        case .nominal:
            return IDRFormatter.amount(from: input) ?? 0
        case .percentage:
            guard let basisPoints = IDRFormatter.basisPoints(from: input) else { return 0 }
            return IDRFormatter.percentageAmount(base: base, basisPoints: basisPoints) ?? Int64.max
        }
    }

    private func requestValue(_ input: String, kind: FinancialInputKind) -> Int64 {
        switch kind {
        case .nominal: IDRFormatter.amount(from: input) ?? 0
        case .percentage: IDRFormatter.basisPoints(from: input) ?? 0
        }
    }

    func addItem() {
        items.append(.init())
    }

    func importReceipt(pages: [Data]) async {
        isImportingReceipt = true
        errorMessage = nil
        defer { isImportingReceipt = false }
        do {
            let draft = try await receiptImporter.importReceipt(from: pages)
            apply(draft)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func confirmReceiptReview() {
        receiptNeedsConfirmation = false
    }

    func setError(_ message: String) {
        errorMessage = message
    }

    private func apply(_ draft: ReceiptDraft) {
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            title = draft.merchantName.map { "Struk \($0)" } ?? "Struk"
        }
        if !draft.items.isEmpty {
            items = draft.items.map {
                .init(name: $0.name, quantity: $0.quantity, price: String($0.totalPrice))
            }
        }
        discount = draft.discount > 0 ? String(draft.discount) : ""
        tax = draft.tax > 0 ? String(draft.tax) : ""
        service = draft.service > 0 ? String(draft.service) : ""
        receiptReviewLines = draft.reviewLines
        receiptNeedsConfirmation = true
    }

    func removeItems(at offsets: IndexSet) {
        for index in offsets where items.indices.contains(index) {
            selectedDiscountItemIDs.remove(items[index].id)
        }
        items.remove(atOffsets: offsets)
        if items.isEmpty { items = [.init()] }
    }

    func create() async -> ExpenseDetail? {
        guard canSubmit else { return nil }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        guard await finalizeAdHocGroupIfNeeded() else { return nil }
        // `finalizeAdHocGroupIfNeeded()` mengisi `group`/`payerID`/
        // `selectedParticipantIDs` lewat `setGroup(_:)` kalau tadinya masih
        // draft ad-hoc; kalau sudah ada grup dari awal (GroupDetailScreen)
        // fungsi itu langsung `return true` tanpa mengubah apapun.
        guard let payerID, let group else { return nil }
        do {
            let discountAmount = resolvedDiscountAmount
            let taxValue = requestValue(tax, kind: taxInputKind)
            let serviceValue = requestValue(service, kind: serviceInputKind)
            let request = CreateExpenseRequest(
                title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                paidByParticipantID: payerID,
                participantIDs: group.members.map(\.participantID).filter(selectedParticipantIDs.contains),
                items: items.map {
                    .init(
                        name: $0.name.trimmingCharacters(in: .whitespacesAndNewlines),
                        quantity: $0.quantity,
                        totalPrice: IDRFormatter.amount(from: $0.price) ?? 0
                    )
                },
                discount: discountAmount > 0 ? .init(
                    mode: discountMode,
                    inputKind: discountInputKind,
                    value: requestValue(discount, kind: discountInputKind),
                    itemPositions: discountMode == .itemSpecific
                        ? items.indices.filter { selectedDiscountItemIDs.contains(items[$0].id) }
                        : nil,
                    manualAllocations: discountMode == .manual
                        ? selectedParticipantIDs.map {
                            .init(
                                participantID: $0,
                                amount: IDRFormatter.amount(from: manualDiscountAmounts[$0] ?? "") ?? 0
                            )
                        }
                        : nil
                ) : nil,
                tax: taxValue > 0 ? .init(inputKind: taxInputKind, value: taxValue, included: taxIncluded) : nil,
                service: serviceValue > 0 ? .init(inputKind: serviceInputKind, value: serviceValue, included: serviceIncluded) : nil,
                declaredTotal: declaredTotal,
                occurredAt: .init(),
                idempotencyKey: UUID().uuidString
            )
            var created = try await client.create(groupID: group.id, request: request)
            created = try await submitItemAssignments(for: created)
            return created
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    /// Kirim assignment per-item ("si ini makan, si ini enggak") yang
    /// ditentukan di form ini SETELAH expense berhasil dibuat -- item baru
    /// punya `id` beneran setelah itu, `position`-nya cocok dengan index
    /// `items` lokal karena backend nyimpen position dari urutan array yang
    /// dikirim (lihat `ExpenseCreationService`, sama seperti `itemPositions`
    /// punya diskon `.itemSpecific`).
    ///
    /// Assignment ke participant BERAKUN oleh pembuat (bukan self-claim)
    /// TIDAK otomatis final -- backend tetap mewajibkan participant itu
    /// sendiri buka expense dan konfirmasi sendiri sebelum expense bisa
    /// finalize (lihat `ItemClaimService`/`ExpenseFinalizationService` di
    /// backend: `hasActed` cuma ke-set milik actor, bukan target). Assignment
    /// ke GUEST langsung berlaku karena guest tidak punya akun untuk
    /// mengonfirmasi sendiri.
    ///
    /// Kalau ad-hoc (grup baru dari Home), `items` lokal tidak dianggap
    /// punya assignment (`itemAssignmentsAreValid` tidak mewajibkannya di
    /// kasus itu) jadi loop ini otomatis no-op untuk alur tersebut.
    private func submitItemAssignments(for expense: ExpenseDetail) async throws -> ExpenseDetail {
        let assignmentsByPosition = Dictionary(uniqueKeysWithValues: items.enumerated().map { ($0.offset, $0.element.assignedParticipantIDs) })
        var didClaim = false
        for item in expense.items {
            guard let participantIDs = assignmentsByPosition[item.position], !participantIDs.isEmpty else { continue }
            for participantID in participantIDs {
                _ = try await client.claim(itemID: item.id, participantID: participantID)
                didClaim = true
            }
        }
        guard didClaim else { return expense }
        return try await client.expense(id: expense.id)
    }
}
