import Foundation

enum DebtSimplifier {
    static func simplify(_ balances: [BalanceEntry]) throws -> [SimplifiedDebt] {
        let total = try MoneyAllocator.checkedSum(balances.map(\.amount))
        guard total == 0 else {
            throw FinancialError.unbalancedBalances(total: total)
        }

        struct MutableBalance {
            let participantID: UUID
            let position: Int
            var amount: Int64
        }

        var debtors: [MutableBalance] = []
        for balance in balances where balance.amount < 0 {
            guard balance.amount != Int64.min else {
                throw FinancialError.arithmeticOverflow
            }
            debtors.append(
                MutableBalance(
                    participantID: balance.participantID,
                    position: balance.position,
                    amount: -balance.amount
                )
            )
        }
        debtors.sort {
            if $0.amount != $1.amount {
                return $0.amount > $1.amount
            }
            if $0.position != $1.position {
                return $0.position < $1.position
            }
            return $0.participantID.uuidString < $1.participantID.uuidString
        }
        var creditors = balances
            .filter { $0.amount > 0 }
            .map {
                MutableBalance(
                    participantID: $0.participantID,
                    position: $0.position,
                    amount: $0.amount
                )
            }
            .sorted {
                if $0.amount != $1.amount {
                    return $0.amount > $1.amount
                }
                if $0.position != $1.position {
                    return $0.position < $1.position
                }
                return $0.participantID.uuidString < $1.participantID.uuidString
            }

        var debtorIndex = 0
        var creditorIndex = 0
        var result: [SimplifiedDebt] = []

        while debtorIndex < debtors.count, creditorIndex < creditors.count {
            let amount = min(debtors[debtorIndex].amount, creditors[creditorIndex].amount)
            result.append(
                SimplifiedDebt(
                    fromParticipantID: debtors[debtorIndex].participantID,
                    toParticipantID: creditors[creditorIndex].participantID,
                    amount: amount
                )
            )
            debtors[debtorIndex].amount -= amount
            creditors[creditorIndex].amount -= amount

            if debtors[debtorIndex].amount == 0 {
                debtorIndex += 1
            }
            if creditors[creditorIndex].amount == 0 {
                creditorIndex += 1
            }
        }

        return result
    }
}
