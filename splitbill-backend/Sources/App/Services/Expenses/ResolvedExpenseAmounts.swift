import Foundation

struct ResolvedExpenseAmounts: Sendable {
    let subtotal: Int64
    let discount: Int64
    let tax: Int64
    let service: Int64
}

enum ExpenseAmountResolver {
    static func resolve(
        items: [CreateExpenseItemRequest],
        discount: CreateDiscountRequest?,
        tax: CreateChargeRequest?,
        service: CreateChargeRequest?,
        declaredTotal: Int64
    ) throws -> ResolvedExpenseAmounts {
        let subtotal = try MoneyAllocator.checkedSum(items.map(\.totalPrice))
        let discountAmount = try resolveDiscount(discount, subtotal: subtotal)
        guard discountAmount <= subtotal else {
            throw FinancialError.discountExceedsSubtotal
        }
        let postDiscount = subtotal - discountAmount

        let taxID = UUID()
        let serviceID = UUID()
        var includedComponents: [IncludedRateComponent] = []
        if let tax, tax.included, tax.inputKind == .percentage {
            includedComponents.append(.init(id: taxID, position: 0, basisPoints: tax.value))
        }
        if let service, service.included, service.inputKind == .percentage {
            includedComponents.append(.init(id: serviceID, position: 1, basisPoints: service.value))
        }
        let includedAmounts = try RateResolver.includedAmounts(gross: postDiscount, components: includedComponents)
        let taxAmount = try nominalCharge(tax, basis: postDiscount, includedAmount: includedAmounts[taxID])
        let serviceAmount = try nominalCharge(service, basis: postDiscount, includedAmount: includedAmounts[serviceID])
        let expected = try MoneyAllocator.checkedAdd(
            postDiscount,
            try MoneyAllocator.checkedAdd(
                tax?.included == false ? taxAmount : 0,
                service?.included == false ? serviceAmount : 0
            )
        )
        guard expected == declaredTotal else {
            throw FinancialError.declaredTotalMismatch(expected: expected, actual: declaredTotal)
        }
        return .init(subtotal: subtotal, discount: discountAmount, tax: taxAmount, service: serviceAmount)
    }

    private static func resolveDiscount(_ discount: CreateDiscountRequest?, subtotal: Int64) throws -> Int64 {
        guard let discount else { return 0 }
        guard discount.value >= 0 else { throw FinancialError.negativeAmount }
        switch discount.inputKind {
        case .nominal:
            return discount.value
        case .percentage:
            return try RateResolver.excludedAmount(base: subtotal, basisPoints: discount.value)
        }
    }

    private static func nominalCharge(
        _ charge: CreateChargeRequest?,
        basis: Int64,
        includedAmount: Int64?
    ) throws -> Int64 {
        guard let charge else { return 0 }
        guard charge.value >= 0 else { throw FinancialError.negativeAmount }
        switch charge.inputKind {
        case .nominal:
            return charge.value
        case .percentage where charge.included:
            return includedAmount ?? 0
        case .percentage:
            return try RateResolver.excludedAmount(base: basis, basisPoints: charge.value)
        }
    }
}
