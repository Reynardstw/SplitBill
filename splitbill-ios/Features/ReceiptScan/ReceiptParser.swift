import Foundation

struct ReceiptParser: Sendable {
    private static let summaryKeywords: [(kind: SummaryKind, words: [String])] = [
        (.discount, ["discount", "diskon", "promo", "potongan"]),
        (.service, ["service", "layanan", "svc"]),
        (.tax, ["tax", "pajak", "pb1", "ppn", "vat"]),
        (.subtotal, ["subtotal", "sub total"]),
        (.total, ["grand total", "total bayar", "amount due", "total"])
    ]

    private static let ignoredWords = [
        "alamat", "address", "telp", "phone", "table", "meja", "cashier", "kasir",
        "transaction", "transaksi", "receipt", "invoice", "payment", "pembayaran",
        "cash", "tunai", "debit", "credit", "qris", "change", "kembali", "thank", "terima kasih"
    ]

    func parse(lines: [ReceiptTextLine]) -> ReceiptDraft {
        var items: [ParsedReceiptItem] = []
        var subtotal: Int64?
        var discount: Int64 = 0
        var tax: Int64 = 0
        var service: Int64 = 0
        var total: Int64?
        var merchantName: String?
        var reviewLines: [ReceiptTextLine] = []

        for line in lines {
            let cleaned = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else { continue }
            let normalized = cleaned.lowercased()

            if line.hasLowConfidence { reviewLines.append(line) }
            if let summary = summaryKind(in: normalized), let amount = trailingAmount(in: cleaned) {
                switch summary {
                case .subtotal: if subtotal == nil { subtotal = amount }
                case .discount: discount = max(discount, amount)
                case .tax: tax = max(tax, amount)
                case .service: service = max(service, amount)
                case .total: total = amount
                }
                continue
            }
            if Self.ignoredWords.contains(where: normalized.contains) { continue }
            guard let amount = trailingAmount(in: cleaned), amount > 0 else {
                if merchantName == nil, looksLikeMerchant(cleaned) { merchantName = cleaned }
                continue
            }
            guard let name = itemName(from: cleaned), name.count >= 2 else { continue }
            items.append(
                .init(
                    name: name,
                    quantity: quantity(in: cleaned),
                    totalPrice: amount,
                    sourceLineID: line.id,
                    hasLowConfidence: line.hasLowConfidence
                )
            )
        }

        let itemSubtotal = items.reduce(Int64.zero) { $0 + $1.totalPrice }
        if subtotal == nil, itemSubtotal > 0 { subtotal = itemSubtotal }
        if total == nil, itemSubtotal > 0 { total = max(0, itemSubtotal - discount + tax + service) }
        return .init(
            merchantName: merchantName,
            items: items,
            subtotal: subtotal,
            discount: discount,
            tax: tax,
            service: service,
            total: total,
            reviewLines: reviewLines
        )
    }

    private enum SummaryKind { case subtotal, discount, tax, service, total }

    private func summaryKind(in text: String) -> SummaryKind? {
        Self.summaryKeywords.first { entry in entry.words.contains(where: text.contains) }?.kind
    }

    private func trailingAmount(in text: String) -> Int64? {
        let pattern = #"(?:rp\.?\s*)?(-?[0-9][0-9.,]*[0-9]|-?[0-9])(?:\s*)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text)
        else { return nil }
        let digits = text[range].filter(\.isNumber)
        return Int64(digits)
    }

    private func itemName(from text: String) -> String? {
        let withoutAmount = text.replacingOccurrences(
            of: #"\s+(?:rp\.?\s*)?-?[0-9][0-9.,]*$"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        let withoutQuantity = withoutAmount.replacingOccurrences(
            of: #"^\s*[0-9]+\s*[xX@]\s*(?:rp\.?\s*)?[0-9][0-9.,]*\s*"#,
            with: "",
            options: .regularExpression
        )
        let cleaned = withoutQuantity.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard cleaned.rangeOfCharacter(from: .letters) != nil else { return nil }
        return cleaned
    }

    private func quantity(in text: String) -> Int {
        let pattern = #"(?:^|\s)([0-9]{1,2})\s*[xX@]"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text),
              let value = Int(text[range]), value > 0
        else { return 1 }
        return value
    }

    private func looksLikeMerchant(_ text: String) -> Bool {
        text.count >= 3 && text.count <= 60 && text.rangeOfCharacter(from: .letters) != nil
    }
}
