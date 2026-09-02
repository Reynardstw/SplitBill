@testable import App
import Testing

@Suite("Expense amount resolver")
struct ExpenseAmountResolverTests {
    @Test("Percentage discount and excluded charges resolve without floating point")
    func percentageInputs() throws {
        let result = try ExpenseAmountResolver.resolve(
            items: [.init(name: "Food", quantity: 1, totalPrice: 100_000)],
            discount: .init(
                mode: .proportional,
                inputKind: .percentage,
                value: 1_000,
                itemPositions: nil,
                manualAllocations: nil
            ),
            tax: .init(inputKind: .percentage, value: 1_100, included: false),
            service: .init(inputKind: .percentage, value: 500, included: false),
            declaredTotal: 104_400
        )

        #expect(result.discount == 10_000)
        #expect(result.tax == 9_900)
        #expect(result.service == 4_500)
    }

    @Test("Multiple included percentage charges are extracted from one shared gross")
    func combinedIncludedCharges() throws {
        let result = try ExpenseAmountResolver.resolve(
            items: [.init(name: "Gross food", quantity: 1, totalPrice: 120_000)],
            discount: nil,
            tax: .init(inputKind: .percentage, value: 1_000, included: true),
            service: .init(inputKind: .percentage, value: 1_000, included: true),
            declaredTotal: 120_000
        )

        #expect(result.tax == 10_000)
        #expect(result.service == 10_000)
        #expect(result.subtotal == 120_000)
    }
}
