@testable import App
import Foundation

enum FinancialTestFixtures {
    static let aliceID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1))
    static let bobID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2))
    static let carolID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 3))
    static let daveID = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 4))

    static let itemOneID = UUID(uuid: (1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1))
    static let itemTwoID = UUID(uuid: (1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 2))

    static let participants = [
        FinancialParticipant(id: aliceID, position: 0),
        FinancialParticipant(id: bobID, position: 1),
        FinancialParticipant(id: carolID, position: 2),
    ]

    static func item(
        id: UUID = itemOneID,
        name: String = "Item",
        totalPrice: Int64,
        position: Int = 0,
        claimants: [UUID]
    ) -> FinancialItem {
        FinancialItem(
            id: id,
            name: name,
            totalPrice: totalPrice,
            position: position,
            claimantIDs: claimants
        )
    }

    static func totalsByParticipant(
        _ result: ExpenseCalculationResult
    ) -> [UUID: ParticipantTotal] {
        Dictionary(uniqueKeysWithValues: result.participantTotals.map {
            ($0.participantID, $0)
        })
    }
}

