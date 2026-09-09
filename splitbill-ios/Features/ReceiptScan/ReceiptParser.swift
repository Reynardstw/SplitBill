import Foundation

struct ReceiptParser: Sendable {
    private static let maxPlausibleItemPrice: Int64 = 50_000_000

    private enum SummaryKind {
        case subtotal, discount, tax, service, total

        case ignoredWithAmount
    }

    private static let summaryKeywords: [(kind: SummaryKind, words: [String])] = [
        (.discount, ["discount", "diskon", "promo", "potongan"]),
        (.service, ["service", "layanan", "svc"]),
        (.tax, ["tax", "pajak", "pb1", "ppn", "vat"]),
        (.subtotal, ["subtotal", "sub total"]),
        (.total, ["grand total", "total bayar", "amount due", "total"]),
        (.ignoredWithAmount, ["tunai", "cash", "kembali", "change", "bayar"])
    ]

    private static let ignoredWords = [
        "alamat", "address", "telp", "phone", "table", "meja", "cashier", "kasir",
        "transaction", "transaksi", "receipt", "invoice", "payment", "pembayaran",
        "debit", "credit", "qris", "thank", "terima kasih",
        "gst", "npwp", "kode struk", "kode transaksi", "no. struk", "nomor struk",
        "tanggal", "date", "time", "waktu", "jam",
        "wifi", "wi-fi", "password", "pass wifi", "kata sandi",
        "mode", "metode", "no.", "nomor", "note", "catatan", "keterangan",
        "save paper", "hemat kertas", "www.", "http", ".com",
        "pelanggan", "customer", "facebook", "twitter", "instagram", "tiktok",
        "powered by", "follow", "ig:", "@"
    ]

    private static let transactionStartMarkers = [
        "kode struk", "kode transaksi", "no. transaksi", "struk no",
        "rcot#", "invoice", "order"
    ]

    private static let minimumPlausibleItemPriceForHeaderDetection: Int64 = 5_000

    func parse(lines: [ReceiptTextLine]) -> ReceiptDraft {
        var reviewLines: [ReceiptTextLine] = []
        for line in lines where line.hasLowConfidence { reviewLines.append(line) }

        let transactionStartIndex = lines.firstIndex { line in
            let normalized = line.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return Self.transactionStartMarkers.contains(where: normalized.contains)
        } ?? 0

        var merchantName: String?
        for line in lines.prefix(transactionStartIndex) {
            let cleaned = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if merchantName == nil, looksLikeMerchant(cleaned) { merchantName = cleaned }
        }

        let body = groupIntoVisualRows(Array(lines[transactionStartIndex...]))
        #if DEBUG
        for (index, line) in body.enumerated() {
            print("[ReceiptGrouped] \(index): \(line.text) (confidence: \(line.confidence))")
        }
        #endif
        let result = parseBody(body)

        var subtotal = result.subtotal
        var total = result.total
        let itemSubtotal = result.items.reduce(Int64.zero) { $0 + $1.totalPrice }
        if subtotal == nil, itemSubtotal > 0 { subtotal = itemSubtotal }

        let totalBasis = result.subtotal ?? itemSubtotal
        if total == nil, totalBasis > 0 {
            total = max(0, totalBasis - result.discount + result.tax + result.service)
        }

        return .init(
            merchantName: merchantName,
            items: result.items,
            subtotal: subtotal,
            discount: result.discount,
            tax: result.tax,
            service: result.service,
            total: total,
            reviewLines: reviewLines
        )
    }

    private func groupIntoVisualRows(_ lines: [ReceiptTextLine]) -> [ReceiptTextLine] {
        var positioned = lines.filter { $0.boundingBox != .zero }
        let unpositioned = lines.filter { $0.boundingBox == .zero }
        guard !positioned.isEmpty else { return lines }

        positioned.sort { $0.boundingBox.midY > $1.boundingBox.midY }

        var rows: [[ReceiptTextLine]] = []
        for line in positioned {
            if var lastRow = rows.last {
                let referenceHeight = lastRow.map(\.boundingBox.height).max() ?? line.boundingBox.height
                let referenceMidY = lastRow.map(\.boundingBox.midY).reduce(0, +) / CGFloat(lastRow.count)
                let tolerance = referenceHeight * 0.3
                if abs(line.boundingBox.midY - referenceMidY) <= tolerance {
                    lastRow.append(line)
                    rows[rows.count - 1] = lastRow
                    continue
                }
            }
            rows.append([line])
        }

        var mergedRows: [ReceiptTextLine] = rows.map { row in
            let sortedRow = row.sorted { $0.boundingBox.minX < $1.boundingBox.minX }
            guard sortedRow.count > 1 else { return sortedRow[0] }
            let text = sortedRow.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.joined(separator: " ")
            let minConfidence = sortedRow.map(\.confidence).min() ?? sortedRow[0].confidence
            let unionBox = sortedRow.dropFirst().reduce(sortedRow[0].boundingBox) { $0.union($1.boundingBox) }
            return ReceiptTextLine(text: text, confidence: minConfidence, page: sortedRow[0].page, boundingBox: unionBox)
        }

        guard let summaryLabelIndex = mergedRows.firstIndex(where: { line in
            summaryKind(in: line.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) != nil
        }) else {
            mergedRows = pairColumnsByPosition(mergedRows)
            return mergedRows + unpositioned
        }

        let summaryLabelY = mergedRows[summaryLabelIndex].boundingBox.midY
        let lastItemNameY = mergedRows[..<summaryLabelIndex]
            .filter { isBareNameLine($0.text) }
            .map(\.boundingBox.midY)
            .min()
        let cutoffY = lastItemNameY.map { ($0 + summaryLabelY) / 2 } ?? summaryLabelY

        let itemRows = mergedRows.filter { $0.boundingBox.midY > cutoffY }
        var summaryRows = mergedRows.filter { $0.boundingBox.midY <= cutoffY }

        if let totalLabelY = summaryRows
            .filter({ summaryKind(in: $0.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) == .total })
            .map(\.boundingBox.midY)
            .max() {
            let totalRowHeight = summaryRows
                .first(where: { summaryKind(in: $0.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) == .total })?
                .boundingBox.height ?? 0

            let footerCutoffY = totalLabelY - (totalRowHeight * 0.5)
            summaryRows = summaryRows.filter { $0.boundingBox.midY >= footerCutoffY }
        }

        let itemSection = pairColumnsByPosition(itemRows)
        let summarySection = pairColumnsByPosition(summaryRows)
        mergedRows = itemSection + summarySection

        return mergedRows + unpositioned
    }

    private func pairColumnsByPosition(_ rows: [ReceiptTextLine]) -> [ReceiptTextLine] {

        let nameCandidates = rows.filter { isBareNameLine($0.text) }
        let amountCandidates = rows.filter { bareAmount(in: $0.text) != nil }

        guard nameCandidates.count >= 2, amountCandidates.count >= 2 else { return rows }

        let nameMaxX = nameCandidates.map(\.boundingBox.maxX).max() ?? 0
        let amountMinX = amountCandidates.map(\.boundingBox.minX).min() ?? 1
        guard nameMaxX <= amountMinX else { return rows }

        let sortedNames = nameCandidates.sorted { $0.boundingBox.midY > $1.boundingBox.midY }
        let sortedAmounts = amountCandidates.sorted { $0.boundingBox.midY > $1.boundingBox.midY }
        let pairCount = min(sortedNames.count, sortedAmounts.count)

        var pairedIDs = Set<UUID>()
        var replacement: [UUID: ReceiptTextLine] = [:]
        for i in 0..<pairCount {
            let nameLine = sortedNames[i]
            let amountLine = sortedAmounts[i]
            pairedIDs.insert(nameLine.id)
            pairedIDs.insert(amountLine.id)
            let mergedText = nameLine.text.trimmingCharacters(in: .whitespacesAndNewlines)
                + " " + amountLine.text.trimmingCharacters(in: .whitespacesAndNewlines)
            replacement[nameLine.id] = ReceiptTextLine(
                text: mergedText,
                confidence: min(nameLine.confidence, amountLine.confidence),
                page: nameLine.page,
                boundingBox: nameLine.boundingBox.union(amountLine.boundingBox)
            )
        }

        return rows.compactMap { line -> ReceiptTextLine? in
            if let merged = replacement[line.id] { return merged }
            if pairedIDs.contains(line.id) { return nil }
            return line
        }
    }

    private struct BodyResult {
        var items: [ParsedReceiptItem] = []
        var subtotal: Int64?
        var discount: Int64 = 0
        var tax: Int64 = 0
        var service: Int64 = 0
        var total: Int64?
    }

    private enum PendingSlot {
        case itemName(ReceiptTextLine)
        case summary(SummaryKind)
    }

    private func parseBody(_ body: [ReceiptTextLine]) -> BodyResult {
        var result = BodyResult()

        var pendingSlots: [PendingSlot] = []
        var pendingQuantities: [Int] = []

        for line in body {
            let cleaned = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else { continue }
            let normalized = cleaned.lowercased()

            if let summary = summaryKind(in: normalized) {
                if let amount = trailingAmount(in: cleaned) {
                    apply(summary, amount: amount, to: &result)
                } else {
                    pendingSlots.append(.summary(summary))
                }
                continue
            }

            if Self.ignoredWords.contains(where: normalized.contains) { continue }

            if let qty = bareQuantity(in: cleaned), pendingSlots.contains(where: { if case .itemName = $0 { true } else { false } }) {
                pendingQuantities.append(qty)
                continue
            }

            if looksLikeDateOrCode(cleaned) { continue }

            if !looksLikeLabeledField(cleaned),
               let amount = trailingAmount(in: cleaned), amount > 0, amount < Self.maxPlausibleItemPrice,
               let name = itemName(from: cleaned), name.count >= 2 {
                result.items.append(.init(
                    name: name,
                    quantity: quantity(in: cleaned),
                    totalPrice: amount,
                    sourceLineID: line.id,
                    hasLowConfidence: line.hasLowConfidence
                ))
                continue
            }

            if isBareNameLine(cleaned) {
                if looksLikeContinuationFragment(cleaned, hasLowConfidence: line.hasLowConfidence),
                   case .itemName(let previousLine)? = pendingSlots.last {
                    let mergedText = previousLine.text.trimmingCharacters(in: .whitespacesAndNewlines) + " " + cleaned
                    let mergedLine = ReceiptTextLine(
                        text: mergedText,
                        confidence: min(previousLine.confidence, line.confidence),
                        page: previousLine.page
                    )
                    pendingSlots[pendingSlots.count - 1] = .itemName(mergedLine)
                    continue
                }
                pendingSlots.append(.itemName(line))
                continue
            }

            if let amount = bareAmount(in: cleaned), !pendingSlots.isEmpty {
                switch pendingSlots.removeFirst() {
                case .itemName(let nameLine):
                    guard amount > 0, amount < Self.maxPlausibleItemPrice else { continue }
                    let qty = pendingQuantities.isEmpty ? 1 : pendingQuantities.removeFirst()
                    result.items.append(.init(
                        name: nameLine.text.trimmingCharacters(in: .whitespacesAndNewlines),
                        quantity: qty,
                        totalPrice: amount,
                        sourceLineID: nameLine.id,
                        hasLowConfidence: nameLine.hasLowConfidence || line.hasLowConfidence
                    ))
                case .summary(let kind):
                    apply(kind, amount: amount, to: &result)
                }
                continue
            }

        }

        return result
    }

    private func apply(_ kind: SummaryKind, amount: Int64, to result: inout BodyResult) {
        switch kind {
        case .subtotal: if result.subtotal == nil { result.subtotal = amount }
        case .discount: result.discount = max(result.discount, amount)
        case .tax: result.tax = max(result.tax, amount)
        case .service: result.service = max(result.service, amount)
        case .total: result.total = amount
        case .ignoredWithAmount: break
        }
    }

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

        let withoutLeadingQuantity = withoutAmount.replacingOccurrences(
            of: #"^\s*[0-9]+\s*[xX@]\s*(?:rp\.?\s*)?[0-9][0-9.,]*\s*"#,
            with: "",
            options: .regularExpression
        )

        let withoutTrailingQuantity = withoutLeadingQuantity.replacingOccurrences(
            of: #"\s+[xX@]\s*[0-9]{1,2}\s*$"#,
            with: "",
            options: .regularExpression
        )
        let cleaned = withoutTrailingQuantity.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        guard cleaned.rangeOfCharacter(from: .letters) != nil else { return nil }
        return cleaned
    }

    private func quantity(in text: String) -> Int {

        let leadingPattern = #"^\s*([0-9]{1,2})\s*[xX@]"#
        if let regex = try? NSRegularExpression(pattern: leadingPattern),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let range = Range(match.range(at: 1), in: text),
           let value = Int(text[range]), value > 0 {
            return value
        }

        let trailingPattern = #"[xX@]\s*([0-9]{1,2})\s*(?:[0-9][0-9.,]*)?\s*$"#
        if let regex = try? NSRegularExpression(pattern: trailingPattern),
           let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let range = Range(match.range(at: 1), in: text),
           let value = Int(text[range]), value > 0 {
            return value
        }
        return 1
    }

    private func looksLikeMerchant(_ text: String) -> Bool {
        text.count >= 3 && text.count <= 60 && text.rangeOfCharacter(from: .letters) != nil
    }

    private func looksLikeDateOrCode(_ text: String) -> Bool {
        let datePattern = #"\d{1,4}[-/]\d{1,2}[-/]\d{1,4}|\d{1,2}:\d{2}(:\d{2})?"#
        if text.range(of: datePattern, options: .regularExpression) != nil { return true }

        let digitsOnly = text.filter(\.isNumber)
        if digitsOnly.count >= 9, !text.contains(","), !text.contains(".") { return true }

        return false
    }

    private func isBareNameLine(_ text: String) -> Bool {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.rangeOfCharacter(from: .letters) != nil else { return false }
        guard cleaned.rangeOfCharacter(from: .decimalDigits) == nil else { return false }
        guard !looksLikeLabeledField(cleaned) else { return false }
        return cleaned.count >= 2 && cleaned.count <= 60
    }

    private func looksLikeLabeledField(_ text: String) -> Bool {
        let pattern = #"^[A-Za-z][A-Za-z0-9 .]{0,20}#?\s*:"#
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    private func looksLikeContinuationFragment(_ text: String, hasLowConfidence: Bool) -> Bool {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.count <= 4 || hasLowConfidence
    }

    private func bareQuantity(in text: String) -> Int? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"^[xX@]\s*([0-9]{1,2})$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned)),
              let range = Range(match.range(at: 1), in: cleaned),
              let value = Int(cleaned[range]), value > 0
        else { return nil }
        return value
    }

    private func bareAmount(in text: String) -> Int64? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let pattern = #"^(?:rp\.?\s*)?([0-9][0-9.,]*)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: cleaned, range: NSRange(cleaned.startIndex..., in: cleaned)),
              let range = Range(match.range(at: 1), in: cleaned)
        else { return nil }
        let digits = cleaned[range].filter(\.isNumber)
        return Int64(digits)
    }
}
