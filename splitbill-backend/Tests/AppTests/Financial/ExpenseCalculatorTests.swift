@testable import App
import Foundation
import Testing

@Suite("Expense calculator")
struct ExpenseCalculatorTests {
    @Test("Multi-claim item is divided deterministically")
    func multiClaimItem() throws {
        let input = ExpenseCalculationInput(
            participants: FinancialTestFixtures.participants,
            items: [
                FinancialTestFixtures.item(
                    totalPrice: 20_000,
                    claimants: FinancialTestFixtures.participants.map(\.id)
                )
            ],
            discount: .none,
            tax: .zeroExcluded,
            service: .zeroExcluded,
            declaredTotal: 20_000
        )

        let result = try ExpenseCalculator.calculate(input)
        let totals = FinancialTestFixtures.totalsByParticipant(result)

        #expect(totals[FinancialTestFixtures.aliceID]?.total == 6_667)
        #expect(totals[FinancialTestFixtures.bobID]?.total == 6_667)
        #expect(totals[FinancialTestFixtures.carolID]?.total == 6_666)
    }

    @Test("Participant without an item remains in the result with zero total")
    func participantWithoutItem() throws {
        let input = ExpenseCalculationInput(
            participants: FinancialTestFixtures.participants,
            items: [
                FinancialTestFixtures.item(
                    totalPrice: 10_000,
                    claimants: [FinancialTestFixtures.aliceID]
                )
            ],
            discount: .none,
            tax: .zeroExcluded,
            service: .zeroExcluded,
            declaredTotal: 10_000
        )

        let totals = FinancialTestFixtures.totalsByParticipant(
            try ExpenseCalculator.calculate(input)
        )

        #expect(totals[FinancialTestFixtures.bobID]?.total == 0)
        #expect(totals[FinancialTestFixtures.carolID]?.total == 0)
    }

    @Test("All-zero subtotals are valid when charges and discount are zero")
    func allSubtotalsZero() throws {
        let input = ExpenseCalculationInput(
            participants: FinancialTestFixtures.participants,
            items: [
                FinancialTestFixtures.item(
                    totalPrice: 0,
                    claimants: [FinancialTestFixtures.aliceID]
                )
            ],
            discount: .none,
            tax: .zeroExcluded,
            service: .zeroExcluded,
            declaredTotal: 0
        )

        let result = try ExpenseCalculator.calculate(input)

        #expect(result.total == 0)
        #expect(result.participantTotals.allSatisfy { $0.total == 0 })
    }

    @Test("Proportional discount follows participant subtotals")
    func proportionalDiscount() throws {
        let participants = Array(FinancialTestFixtures.participants.prefix(2))
        let input = ExpenseCalculationInput(
            participants: participants,
            items: [
                FinancialTestFixtures.item(
                    totalPrice: 30_000,
                    claimants: [FinancialTestFixtures.aliceID]
                ),
                FinancialTestFixtures.item(
                    id: FinancialTestFixtures.itemTwoID,
                    totalPrice: 10_000,
                    position: 1,
                    claimants: [FinancialTestFixtures.bobID]
                ),
            ],
            discount: .proportional(amount: 4_000),
            tax: .zeroExcluded,
            service: .zeroExcluded,
            declaredTotal: 36_000
        )

        let totals = FinancialTestFixtures.totalsByParticipant(
            try ExpenseCalculator.calculate(input)
        )

        #expect(totals[FinancialTestFixtures.aliceID]?.discount == 3_000)
        #expect(totals[FinancialTestFixtures.bobID]?.discount == 1_000)
    }

    @Test("Equal discount redistributes after a small subtotal reaches its cap")
    func equalDiscountWithCap() throws {
        let participants = Array(FinancialTestFixtures.participants.prefix(2))
        let input = ExpenseCalculationInput(
            participants: participants,
            items: [
                FinancialTestFixtures.item(
                    totalPrice: 1_000,
                    claimants: [FinancialTestFixtures.aliceID]
                ),
                FinancialTestFixtures.item(
                    id: FinancialTestFixtures.itemTwoID,
                    totalPrice: 9_000,
                    position: 1,
                    claimants: [FinancialTestFixtures.bobID]
                ),
            ],
            discount: .equal(amount: 4_000),
            tax: .zeroExcluded,
            service: .zeroExcluded,
            declaredTotal: 6_000
        )

        let totals = FinancialTestFixtures.totalsByParticipant(
            try ExpenseCalculator.calculate(input)
        )

        #expect(totals[FinancialTestFixtures.aliceID]?.discount == 1_000)
        #expect(totals[FinancialTestFixtures.bobID]?.discount == 3_000)
    }

    @Test("Item-specific discount only affects selected item claimants")
    func itemSpecificDiscount() throws {
        let participants = Array(FinancialTestFixtures.participants.prefix(2))
        let input = ExpenseCalculationInput(
            participants: participants,
            items: [
                FinancialTestFixtures.item(
                    totalPrice: 12_000,
                    claimants: [FinancialTestFixtures.aliceID, FinancialTestFixtures.bobID]
                ),
                FinancialTestFixtures.item(
                    id: FinancialTestFixtures.itemTwoID,
                    totalPrice: 8_000,
                    position: 1,
                    claimants: [FinancialTestFixtures.bobID]
                ),
            ],
            discount: .itemSpecific(
                amount: 3_000,
                itemIDs: [FinancialTestFixtures.itemOneID]
            ),
            tax: .zeroExcluded,
            service: .zeroExcluded,
            declaredTotal: 17_000
        )

        let totals = FinancialTestFixtures.totalsByParticipant(
            try ExpenseCalculator.calculate(input)
        )

        #expect(totals[FinancialTestFixtures.aliceID]?.discount == 1_500)
        #expect(totals[FinancialTestFixtures.bobID]?.discount == 1_500)
    }

    @Test("Valid manual discount reconciles exactly")
    func manualDiscountValid() throws {
        let participants = Array(FinancialTestFixtures.participants.prefix(2))
        let input = twoParticipantExpense(
            participants: participants,
            discount: .manual(
                amount: 3_000,
                allocations: [
                    FinancialTestFixtures.aliceID: 2_000,
                    FinancialTestFixtures.bobID: 1_000,
                ]
            ),
            declaredTotal: 12_000
        )

        let result = try ExpenseCalculator.calculate(input)

        #expect(result.discount == 3_000)
        #expect(result.total == 12_000)
    }

    @Test("Invalid manual discount is rejected")
    func manualDiscountInvalid() {
        let participants = Array(FinancialTestFixtures.participants.prefix(2))
        let input = twoParticipantExpense(
            participants: participants,
            discount: .manual(
                amount: 3_000,
                allocations: [FinancialTestFixtures.aliceID: 2_000]
            ),
            declaredTotal: 12_000
        )

        do {
            _ = try ExpenseCalculator.calculate(input)
            #expect(Bool(false), "Expected invalid manual discount")
        } catch let error as FinancialError {
            #expect(error == .invalidManualDiscount)
        } catch {
            #expect(Bool(false), "Unexpected error type: \(error)")
        }
    }

    @Test("Tax and service are proportional to post-discount bases")
    func taxAndServiceAfterDiscount() throws {
        let participants = Array(FinancialTestFixtures.participants.prefix(2))
        let input = ExpenseCalculationInput(
            participants: participants,
            items: [
                FinancialTestFixtures.item(
                    totalPrice: 30_000,
                    claimants: [FinancialTestFixtures.aliceID]
                ),
                FinancialTestFixtures.item(
                    id: FinancialTestFixtures.itemTwoID,
                    totalPrice: 10_000,
                    position: 1,
                    claimants: [FinancialTestFixtures.bobID]
                ),
            ],
            discount: .proportional(amount: 4_000),
            tax: FinancialCharge(amount: 3_600, inclusion: .excluded),
            service: FinancialCharge(amount: 1_800, inclusion: .excluded),
            declaredTotal: 41_400
        )

        let totals = FinancialTestFixtures.totalsByParticipant(
            try ExpenseCalculator.calculate(input)
        )

        #expect(totals[FinancialTestFixtures.aliceID]?.tax == 2_700)
        #expect(totals[FinancialTestFixtures.aliceID]?.service == 1_350)
        #expect(totals[FinancialTestFixtures.bobID]?.tax == 900)
        #expect(totals[FinancialTestFixtures.bobID]?.service == 450)
    }

    @Test("Included tax is reported without increasing payable total")
    func includedTax() throws {
        let participants = Array(FinancialTestFixtures.participants.prefix(2))
        let input = ExpenseCalculationInput(
            participants: participants,
            items: [
                FinancialTestFixtures.item(
                    totalPrice: 11_000,
                    claimants: participants.map(\.id)
                )
            ],
            discount: .none,
            tax: FinancialCharge(amount: 1_000, inclusion: .included),
            service: .zeroExcluded,
            declaredTotal: 11_000
        )

        let result = try ExpenseCalculator.calculate(input)

        #expect(result.tax == 1_000)
        #expect(result.total == 11_000)
        #expect(try MoneyAllocator.checkedSum(result.participantTotals.map(\.tax)) == 1_000)
    }

    @Test("A one-rupiah item remains balanced")
    func oneRupiahDifference() throws {
        let input = ExpenseCalculationInput(
            participants: FinancialTestFixtures.participants,
            items: [
                FinancialTestFixtures.item(
                    totalPrice: 1,
                    claimants: FinancialTestFixtures.participants.map(\.id)
                )
            ],
            discount: .none,
            tax: .zeroExcluded,
            service: .zeroExcluded,
            declaredTotal: 1
        )

        let result = try ExpenseCalculator.calculate(input)

        #expect(result.total == 1)
        #expect(try MoneyAllocator.checkedSum(result.participantTotals.map(\.total)) == 1)
    }

    @Test("Declared total mismatch rejects finalization input")
    func declaredTotalMismatch() {
        let input = ExpenseCalculationInput(
            participants: [FinancialTestFixtures.participants[0]],
            items: [
                FinancialTestFixtures.item(
                    totalPrice: 10_000,
                    claimants: [FinancialTestFixtures.aliceID]
                )
            ],
            discount: .none,
            tax: .zeroExcluded,
            service: .zeroExcluded,
            declaredTotal: 9_999
        )

        do {
            _ = try ExpenseCalculator.calculate(input)
            #expect(Bool(false), "Expected total mismatch")
        } catch let error as FinancialError {
            #expect(error == .declaredTotalMismatch(expected: 10_000, actual: 9_999))
        } catch {
            #expect(Bool(false), "Unexpected error type: \(error)")
        }
    }

    private func twoParticipantExpense(
        participants: [FinancialParticipant],
        discount: DiscountAllocation,
        declaredTotal: Int64
    ) -> ExpenseCalculationInput {
        ExpenseCalculationInput(
            participants: participants,
            items: [
                FinancialTestFixtures.item(
                    totalPrice: 10_000,
                    claimants: [FinancialTestFixtures.aliceID]
                ),
                FinancialTestFixtures.item(
                    id: FinancialTestFixtures.itemTwoID,
                    totalPrice: 5_000,
                    position: 1,
                    claimants: [FinancialTestFixtures.bobID]
                ),
            ],
            discount: discount,
            tax: .zeroExcluded,
            service: .zeroExcluded,
            declaredTotal: declaredTotal
        )
    }
}

