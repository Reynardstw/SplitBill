@testable import App
import Foundation
import Testing

@Suite("Rate resolver")
struct RateResolverTests {
    @Test("Excluded percentage rounds half up without floating point")
    func excludedPercentage() throws {
        #expect(try RateResolver.excludedAmount(base: 5, basisPoints: 1_000) == 1)
        #expect(try RateResolver.excludedAmount(base: 10_001, basisPoints: 1_000) == 1_000)
    }

    @Test("Combined included percentages preserve gross amount")
    func includedPercentages() throws {
        let taxID = UUID(uuid: (2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1))
        let serviceID = UUID(uuid: (2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2))
        let result = try RateResolver.includedAmounts(
            gross: 11_200,
            components: [
                IncludedRateComponent(id: taxID, position: 0, basisPoints: 1_000),
                IncludedRateComponent(id: serviceID, position: 1, basisPoints: 200),
            ]
        )

        #expect(result[taxID] == 1_000)
        #expect(result[serviceID] == 200)
    }
}

