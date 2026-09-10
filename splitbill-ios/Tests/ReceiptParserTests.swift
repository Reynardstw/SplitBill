@testable import SplitBill
import Foundation
import Testing

@Suite("Receipt parser")
struct ReceiptParserTests {
    /// Tata letak Pawoon: kuantitas di kolom tengah, nominal rata kanan.
    /// Baris metadata (kode struk, meja, tanggal, kasir, pelanggan) tidak punya
    /// nominal di kolom harga, jadi harus tersaring tanpa daftar kata terlarang.
    @Test("Hanya baris yang punya nominal di kolom harga yang menjadi barang")
    func columnLayoutKeepsOnlyPricedRows() {
        let draft = ReceiptParser().parse(lines: [
            .init(text: "Kode Struk : 9873982342341", confidence: 1.0, boundingBox: .init(x: 0.0833, y: 0.7677, width: 0.4792, height: 0.0127)),
            .init(text: "No. Meja : 3", confidence: 1.0, boundingBox: .init(x: 0.0792, y: 0.7405, width: 0.1917, height: 0.0145)),
            .init(text: "Tanggal : 2017-07-23 08:45:34", confidence: 1.0, boundingBox: .init(x: 0.0792, y: 0.7151, width: 0.5167, height: 0.0163)),
            .init(text: "Kasir : Ibrahim Abdullah", confidence: 1.0, boundingBox: .init(x: 0.0833, y: 0.6933, width: 0.3792, height: 0.0127)),
            .init(text: "Pelanggan : Bilal Fahreda", confidence: 1.0, boundingBox: .init(x: 0.0833, y: 0.6661, width: 0.4042, height: 0.0145)),
            .init(text: "Martabak Original", confidence: 1.0, boundingBox: .init(x: 0.0833, y: 0.6189, width: 0.2917, height: 0.0145)),
            .init(text: "Es Teh Manis", confidence: 1.0, boundingBox: .init(x: 0.0750, y: 0.5826, width: 0.2208, height: 0.0163)),
            .init(text: "Martabak Telur", confidence: 1.0, boundingBox: .init(x: 0.0750, y: 0.5481, width: 0.2500, height: 0.0163)),
            .init(text: "x2", confidence: 1.0, boundingBox: .init(x: 0.6333, y: 0.6171, width: 0.0500, height: 0.0163)),
            .init(text: "x1", confidence: 1.0, boundingBox: .init(x: 0.6333, y: 0.5826, width: 0.0500, height: 0.0163)),
            .init(text: "x1", confidence: 1.0, boundingBox: .init(x: 0.6333, y: 0.5481, width: 0.0542, height: 0.0200)),
            .init(text: "Subtotal", confidence: 1.0, boundingBox: .init(x: 0.0748, y: 0.4969, width: 0.1462, height: 0.0170)),
            .init(text: "PPN (10%)", confidence: 1.0, boundingBox: .init(x: 0.0748, y: 0.4624, width: 0.1878, height: 0.0171)),
            .init(text: "Total", confidence: 1.0, boundingBox: .init(x: 0.0750, y: 0.4283, width: 0.0917, height: 0.0163)),
            .init(text: "40,000", confidence: 1.0, boundingBox: .init(x: 0.7623, y: 0.6150, width: 0.1254, height: 0.0186)),
            .init(text: "4,000", confidence: 1.0, boundingBox: .init(x: 0.7833, y: 0.5826, width: 0.1042, height: 0.0163)),
            .init(text: "33,000", confidence: 1.0, boundingBox: .init(x: 0.7581, y: 0.5460, width: 0.1337, height: 0.0223)),
            .init(text: "77,000", confidence: 1.0, boundingBox: .init(x: 0.7624, y: 0.4936, width: 0.1293, height: 0.0237)),
            .init(text: "7,700", confidence: 1.0, boundingBox: .init(x: 0.7833, y: 0.4628, width: 0.1083, height: 0.0200)),
            .init(text: "84,700", confidence: 1.0, boundingBox: .init(x: 0.7625, y: 0.4265, width: 0.1250, height: 0.0181))
        ])

        #expect(draft.items.map(\.name) == ["Martabak Original", "Es Teh Manis", "Martabak Telur"])
        #expect(draft.items.map(\.totalPrice) == [40_000, 4_000, 33_000])
        #expect(draft.subtotal == 77_000)
        #expect(draft.tax == 7_700)
        #expect(draft.total == 84_700)
    }

    /// Judul bill sepenuhnya milik pengguna -- hasil scan tidak boleh menamainya.
    @Test("Nama merchant tidak pernah diisi dari hasil scan")
    func neverNamesTheBill() {
        let draft = ReceiptParser().parse(lines: [
            .init(text: "WARUNG MAKAN SEDAP", confidence: 1.0, boundingBox: .init(x: 0.2, y: 0.90, width: 0.6, height: 0.02)),
            .init(text: "Nasi Goreng", confidence: 1.0, boundingBox: .init(x: 0.08, y: 0.70, width: 0.30, height: 0.02)),
            .init(text: "25,000", confidence: 1.0, boundingBox: .init(x: 0.75, y: 0.70, width: 0.15, height: 0.02)),
            .init(text: "Ayam Bakar", confidence: 1.0, boundingBox: .init(x: 0.08, y: 0.66, width: 0.30, height: 0.02)),
            .init(text: "30,000", confidence: 1.0, boundingBox: .init(x: 0.75, y: 0.66, width: 0.15, height: 0.02))
        ])

        #expect(draft.merchantName == nil)
        #expect(draft.items.count == 2)
    }

    /// Tanpa kolom harga yang jelas, daftar barang sengaja dibiarkan kosong:
    /// menebak isinya lebih berbahaya daripada meminta pengguna mengetik sendiri.
    @Test("Struk tanpa kolom harga menghasilkan daftar kosong, bukan tebakan")
    func noPriceColumnYieldsNothing() {
        let draft = ReceiptParser().parse(lines: [
            .init(text: "TOKO SERBA ADA", confidence: 1.0, boundingBox: .init(x: 0.2, y: 0.90, width: 0.6, height: 0.02)),
            .init(text: "Jl. Merdeka No. 10", confidence: 1.0, boundingBox: .init(x: 0.1, y: 0.86, width: 0.7, height: 0.02)),
            .init(text: "Telp 021-5551234", confidence: 1.0, boundingBox: .init(x: 0.1, y: 0.82, width: 0.5, height: 0.02))
        ])

        #expect(draft.items.isEmpty)
    }

    @Test("Baris berkeyakinan rendah tetap ditandai untuk ditinjau")
    func flagsLowConfidenceLines() {
        let draft = ReceiptParser().parse(lines: [
            .init(text: "Kopi Susu", confidence: 0.4, boundingBox: .init(x: 0.08, y: 0.70, width: 0.30, height: 0.02)),
            .init(text: "18,000", confidence: 1.0, boundingBox: .init(x: 0.75, y: 0.70, width: 0.15, height: 0.02)),
            .init(text: "Roti Bakar", confidence: 1.0, boundingBox: .init(x: 0.08, y: 0.66, width: 0.30, height: 0.02)),
            .init(text: "22,000", confidence: 1.0, boundingBox: .init(x: 0.75, y: 0.66, width: 0.15, height: 0.02))
        ])

        #expect(draft.reviewLines.contains { $0.text == "Kopi Susu" })
        #expect(draft.items.first { $0.name == "Kopi Susu" }?.hasLowConfidence == true)
    }
}
