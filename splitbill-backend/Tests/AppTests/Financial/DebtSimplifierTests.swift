@testable import App
import Testing

@Suite("Debt simplifier")
struct DebtSimplifierTests {
    @Test("All zero balances produce no settlements")
    func allZero() throws {
        let result = try DebtSimplifier.simplify([
            BalanceEntry(participantID: FinancialTestFixtures.aliceID, amount: 0, position: 0),
            BalanceEntry(participantID: FinancialTestFixtures.bobID, amount: 0, position: 1),
        ])

        #expect(result.isEmpty)
    }

    @Test("One payer can receive from every debtor")
    func onePayerCoversAll() throws {
        let result = try DebtSimplifier.simplify([
            BalanceEntry(participantID: FinancialTestFixtures.aliceID, amount: -10_000, position: 0),
            BalanceEntry(participantID: FinancialTestFixtures.bobID, amount: -5_000, position: 1),
            BalanceEntry(participantID: FinancialTestFixtures.carolID, amount: 15_000, position: 2),
        ])

        #expect(result == [
            SimplifiedDebt(
                fromParticipantID: FinancialTestFixtures.aliceID,
                toParticipantID: FinancialTestFixtures.carolID,
                amount: 10_000
            ),
            SimplifiedDebt(
                fromParticipantID: FinancialTestFixtures.bobID,
                toParticipantID: FinancialTestFixtures.carolID,
                amount: 5_000
            ),
        ])
    }

    @Test("Many debtors and creditors settle deterministically")
    func manyDebtorsAndCreditors() throws {
        let result = try DebtSimplifier.simplify([
            BalanceEntry(participantID: FinancialTestFixtures.aliceID, amount: -7_000, position: 0),
            BalanceEntry(participantID: FinancialTestFixtures.bobID, amount: -3_000, position: 1),
            BalanceEntry(participantID: FinancialTestFixtures.carolID, amount: 6_000, position: 2),
            BalanceEntry(participantID: FinancialTestFixtures.daveID, amount: 4_000, position: 3),
        ])

        #expect(result == [
            SimplifiedDebt(
                fromParticipantID: FinancialTestFixtures.aliceID,
                toParticipantID: FinancialTestFixtures.carolID,
                amount: 6_000
            ),
            SimplifiedDebt(
                fromParticipantID: FinancialTestFixtures.aliceID,
                toParticipantID: FinancialTestFixtures.daveID,
                amount: 1_000
            ),
            SimplifiedDebt(
                fromParticipantID: FinancialTestFixtures.bobID,
                toParticipantID: FinancialTestFixtures.daveID,
                amount: 3_000
            ),
        ])
    }

    @Test("Unbalanced balances are rejected")
    func unbalancedInput() {
        do {
            _ = try DebtSimplifier.simplify([
                BalanceEntry(participantID: FinancialTestFixtures.aliceID, amount: -5_000, position: 0),
                BalanceEntry(participantID: FinancialTestFixtures.bobID, amount: 4_999, position: 1),
            ])
            #expect(Bool(false), "Expected unbalanced input")
        } catch let error as FinancialError {
            #expect(error == .unbalancedBalances(total: -1))
        } catch {
            #expect(Bool(false), "Unexpected error type: \(error)")
        }
    }
}

