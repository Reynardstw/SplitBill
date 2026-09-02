import Foundation

@MainActor
enum IDRFormatter {
    private static let formatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "IDR"
        formatter.currencySymbol = "Rp"
        formatter.maximumFractionDigits = 0
        formatter.locale = Locale(identifier: "id_ID")
        return formatter
    }()

    static func string(from amount: Int64) -> String {
        formatter.string(from: NSNumber(value: amount)) ?? "Rp\(amount)"
    }

    static func amount(from input: String) -> Int64? {
        let digits = input.filter(\.isNumber)
        return digits.isEmpty ? nil : Int64(digits)
    }

    static func basisPoints(from percentage: String) -> Int64? {
        let normalized = percentage.replacingOccurrences(of: ",", with: ".")
        guard let decimal = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")), decimal >= 0 else {
            return nil
        }
        var scaled = decimal * 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &scaled, 0, .plain)
        return NSDecimalNumber(decimal: rounded).int64Value
    }

    static func percentageAmount(base: Int64, basisPoints: Int64) -> Int64? {
        guard base >= 0, basisPoints >= 0 else { return nil }
        let (product, overflow) = base.multipliedReportingOverflow(by: basisPoints)
        guard !overflow else { return nil }
        let quotient = product / 10_000
        let remainder = product % 10_000
        return quotient + (remainder * 2 >= 10_000 ? 1 : 0)
    }
}
