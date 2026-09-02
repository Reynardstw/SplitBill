@testable import App
import Testing

@Suite("Money allocator")
struct MoneyAllocatorTests {
    @Test("Rp20.000 divided by three preserves every rupiah")
    func twentyThousandDividedByThree() throws {
        let recipients = FinancialTestFixtures.participants.map {
            MoneyAllocationRecipient(id: $0.id, position: $0.position, weight: 1)
        }

        let result = try MoneyAllocator.equal(total: 20_000, recipients: recipients)

        #expect(result[FinancialTestFixtures.aliceID] == 6_667)
        #expect(result[FinancialTestFixtures.bobID] == 6_667)
        #expect(result[FinancialTestFixtures.carolID] == 6_666)
        #expect(try MoneyAllocator.checkedSum(result.values) == 20_000)
    }

    @Test("One-rupiah remainder follows stable participant order")
    func oneRupiahRemainder() throws {
        let recipients = FinancialTestFixtures.participants.map {
            MoneyAllocationRecipient(id: $0.id, position: $0.position, weight: 1)
        }

        let result = try MoneyAllocator.proportional(total: 1, recipients: recipients)

        #expect(result[FinancialTestFixtures.aliceID] == 1)
        #expect(result[FinancialTestFixtures.bobID] == 0)
        #expect(result[FinancialTestFixtures.carolID] == 0)
    }
}

