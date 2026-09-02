import Foundation
import Observation

@MainActor
@Observable
final class ManualExpenseViewModel {
    struct ItemDraft: Identifiable, Equatable {
        let id: UUID
        var name: String
        var quantity: Int
        var price: String

        init(id: UUID = UUID(), name: String = "", quantity: Int = 1, price: String = "") {
            self.id = id
            self.name = name
            self.quantity = quantity
            self.price = price
        }
    }

    let group: GroupDetail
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

    init(group: GroupDetail, client: any ExpenseClient, receiptImporter: any ReceiptImporter) {
        self.group = group
        self.client = client
        self.receiptImporter = receiptImporter
        let participantIDs = Set(group.members.map(\.participantID))
        self.selectedParticipantIDs = participantIDs
        self.payerID = group.members.first?.participantID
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

    var canSubmit: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        payerID != nil &&
        payerID.map(selectedParticipantIDs.contains) == true &&
        !selectedParticipantIDs.isEmpty &&
        !items.isEmpty &&
        items.allSatisfy { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && IDRFormatter.amount(from: $0.price) != nil } &&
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
        guard canSubmit, let payerID else { return nil }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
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
            return try await client.create(groupID: group.id, request: request)
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }
}
