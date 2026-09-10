import CoreGraphics
import Foundation

/// Menyusun draf bill dari baris-baris hasil OCR.
///
/// Daftar barang ditentukan oleh `ColumnReceiptParser` -- lewat posisi kolom,
/// bukan tebakan kata. Pendekatan lama ("baris apa pun yang berujung angka
/// adalah barang", disaring daftar kata terlarang) sudah dibuang: daftarnya
/// tidak pernah selesai, dan alamat, nomor invoice, serta footer terus lolos.
///
/// Yang tersisa di sini hanya pembacaan ringkasan (subtotal, diskon, pajak,
/// service, total), yang memang cukup ditentukan oleh kata kuncinya sendiri.
struct ReceiptParser: Sendable {
    private let columnParser = ColumnReceiptParser()

    private static let summaryKeywords: [(kind: SummaryKind, words: [String])] = [
        (.discount, ["discount", "diskon", "promo", "potongan"]),
        (.service, ["service", "layanan", "svc", "sc"]),
        (.tax, ["tax", "pajak", "pb1", "ppn", "vat"]),
        (.subtotal, ["subtotal", "sub total"]),
        (.total, ["grand total", "total bayar", "amount due", "total"])
    ]

    private enum SummaryKind {
        case subtotal, discount, tax, service, total
    }

    private struct Summary {
        var subtotal: Int64?
        var discount: Int64 = 0
        var tax: Int64 = 0
        var service: Int64 = 0
        var total: Int64?
    }

    func parse(lines: [ReceiptTextLine]) -> ReceiptDraft {
        let reviewLines = lines.filter(\.hasLowConfidence)

        // Kalau kolom harga tidak ditemukan, daftar barang sengaja dibiarkan
        // kosong. Menebak isinya lebih berbahaya daripada membiarkan pengguna
        // mengetik sendiri: tebakan yang tampak meyakinkan mudah lolos dari
        // pemeriksaan, dan ini menyangkut uang.
        let outcome = columnParser.parse(lines: lines)
        let items = outcome.items.map {
            ParsedReceiptItem(
                name: $0.name,
                quantity: $0.quantity,
                totalPrice: $0.amount,
                sourceLineID: $0.sourceLineID,
                hasLowConfidence: $0.hasLowConfidence
            )
        }

        let summary = readSummary(from: lines)

        var subtotal = summary.subtotal
        let itemSubtotal = items.reduce(Int64.zero) { $0 + $1.totalPrice }
        if subtotal == nil, itemSubtotal > 0 { subtotal = itemSubtotal }

        var total = summary.total
        let totalBasis = summary.subtotal ?? itemSubtotal
        if total == nil, totalBasis > 0 {
            total = max(0, totalBasis - summary.discount + summary.tax + summary.service)
        }

        return .init(
            merchantName: nil,
            items: items,
            subtotal: subtotal,
            discount: summary.discount,
            tax: summary.tax,
            service: summary.service,
            total: total,
            reviewLines: reviewLines
        )
    }

    /// Angka ringkasan dibaca dari baris yang memuat kata kuncinya, atau dari
    /// baris angka yang sejajar dengannya kalau nominalnya tercetak di kolom
    /// terpisah.
    private func readSummary(from lines: [ReceiptTextLine]) -> Summary {
        var summary = Summary()

        for line in lines {
            let normalized = line.text.lowercased()
            guard let kind = summaryKind(in: normalized) else { continue }

            let amount = amount(in: line.text) ?? alignedAmount(with: line, in: lines)
            guard let amount, amount > 0 else { continue }

            switch kind {
            case .subtotal: if summary.subtotal == nil { summary.subtotal = amount }
            case .discount: summary.discount = max(summary.discount, amount)
            case .tax: summary.tax = max(summary.tax, amount)
            case .service: summary.service = max(summary.service, amount)
            case .total: if summary.total == nil { summary.total = amount }
            }
        }

        return summary
    }

    private func summaryKind(in normalized: String) -> SummaryKind? {
        for entry in Self.summaryKeywords where entry.words.contains(where: normalized.contains) {
            return entry.kind
        }
        return nil
    }

    /// Nominal yang berdiri sendiri di baris lain, sebaris secara vertikal.
    private func alignedAmount(with line: ReceiptTextLine, in lines: [ReceiptTextLine]) -> Int64? {
        guard line.boundingBox != .zero else { return nil }
        let tolerance = max(line.boundingBox.height, 0.01) * 0.6
        return lines
            .filter { candidate in
                candidate.id != line.id
                    && candidate.boundingBox != .zero
                    && abs(candidate.boundingBox.midY - line.boundingBox.midY) <= tolerance
                    && candidate.boundingBox.minX > line.boundingBox.minX
            }
            .compactMap { amount(in: $0.text) }
            .max()
    }

    /// Nominal terakhir dalam sebuah teks. Titik dan koma selalu diperlakukan
    /// sebagai pemisah ribuan -- pada struk rupiah tidak pernah desimal.
    private func amount(in text: String) -> Int64? {
        var best: Int64?
        var digits = ""

        func flush() {
            defer { digits = "" }
            guard digits.count >= 3, let value = Int64(digits) else { return }
            best = value
        }

        for character in text {
            if character.isNumber {
                digits.append(character)
            } else if character == "." || character == "," {
                continue
            } else {
                flush()
            }
        }
        flush()

        return best
    }
}
