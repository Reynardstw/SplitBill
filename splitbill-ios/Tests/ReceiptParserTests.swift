@testable import SplitBill
import Foundation
import Testing

@Suite("Receipt parser")
struct ReceiptParserTests {
    @Test("Indonesian receipt separates items and financial summaries")
    func indonesianReceipt() {
        let lines = [
            ReceiptTextLine(text: "KEDAI SENJA", confidence: 0.99),
            ReceiptTextLine(text: "Nasi Goreng 20.000", confidence: 0.98),
            ReceiptTextLine(text: "2 x 5.000 Es Teh 10.000", confidence: 0.96),
            ReceiptTextLine(text: "SUBTOTAL 30.000", confidence: 0.99),
            ReceiptTextLine(text: "DISKON 3.000", confidence: 0.97),
            ReceiptTextLine(text: "PB1 2.700", confidence: 0.98),
            ReceiptTextLine(text: "SERVICE 1.500", confidence: 0.97),
            ReceiptTextLine(text: "TOTAL 31.200", confidence: 0.99),
            ReceiptTextLine(text: "QRIS 31.200", confidence: 0.99)
        ]

        let draft = ReceiptParser().parse(lines: lines)

        #expect(draft.items.count == 2)
        #expect(draft.items.map(\.totalPrice) == [20_000, 10_000])
        #expect(draft.items[1].quantity == 2)
        #expect(draft.subtotal == 30_000)
        #expect(draft.discount == 3_000)
        #expect(draft.tax == 2_700)
        #expect(draft.service == 1_500)
        #expect(draft.total == 31_200)
    }

    @Test("Low-confidence item is included but flagged for review")
    func lowConfidence() throws {
        let line = ReceiptTextLine(text: "Sate Ayam 25000", confidence: 0.52)
        let draft = ReceiptParser().parse(lines: [line])

        let item = try #require(draft.items.first)
        #expect(item.hasLowConfidence)
        #expect(draft.reviewLines == [line])
    }

    @Test("Non-item metadata and duplicate subtotal labels are ignored")
    func ignoresMetadata() {
        let draft = ReceiptParser().parse(lines: [
            .init(text: "Alamat Jalan Sudirman 10", confidence: 0.99),
            .init(text: "No Transaksi 123456", confidence: 0.99),
            .init(text: "Kopi Susu 18000", confidence: 0.99),
            .init(text: "SUBTOTAL 18000", confidence: 0.99),
            .init(text: "SUB TOTAL 18000", confidence: 0.99),
            .init(text: "Tunai 20000", confidence: 0.99),
            .init(text: "Kembali 2000", confidence: 0.99)
        ])

        #expect(draft.items.count == 1)
        #expect(draft.items.first?.name == "Kopi Susu")
        #expect(draft.subtotal == 18_000)
    }
}
