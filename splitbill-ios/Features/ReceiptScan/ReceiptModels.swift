import CoreGraphics
import Foundation

struct ReceiptTextLine: Identifiable, Equatable, Sendable {
    let id: UUID
    let text: String
    let confidence: Float
    let page: Int
    /// Posisi baris ini di gambar, normalized 0-1, ORIGIN KIRI-BAWAH (sesuai
    /// `BoundingBoxProviding.boundingBox` dari Vision framework). Dipakai
    /// buat mengelompokkan potongan teks yang Vision baca sebagai observation
    /// terpisah tapi sebenarnya satu baris visual yang sama (nama item di
    /// kolom kiri, harga di kolom kanan, dst) — lihat `ReceiptParser`.
    ///
    /// Default `.zero` dipakai untuk baris yang dibuat manual (mis. di test,
    /// atau baris hasil gabungan internal parser) yang gak punya posisi asli
    /// dari Vision — baris begini gak akan dikelompokkan dengan baris lain
    /// berbasis posisi, cuma diproses apa adanya.
    let boundingBox: CGRect

    init(id: UUID = UUID(), text: String, confidence: Float, page: Int = 0, boundingBox: CGRect = .zero) {
        self.id = id
        self.text = text
        self.confidence = confidence
        self.page = page
        self.boundingBox = boundingBox
    }

    var hasLowConfidence: Bool { confidence < 0.75 }
}

struct ParsedReceiptItem: Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
    var quantity: Int
    var totalPrice: Int64
    let sourceLineID: UUID
    let hasLowConfidence: Bool

    init(
        id: UUID = UUID(),
        name: String,
        quantity: Int,
        totalPrice: Int64,
        sourceLineID: UUID,
        hasLowConfidence: Bool
    ) {
        self.id = id
        self.name = name
        self.quantity = quantity
        self.totalPrice = totalPrice
        self.sourceLineID = sourceLineID
        self.hasLowConfidence = hasLowConfidence
    }
}

struct ReceiptDraft: Equatable, Sendable {
    var merchantName: String?
    var items: [ParsedReceiptItem]
    var subtotal: Int64?
    var discount: Int64
    var tax: Int64
    var service: Int64
    var total: Int64?
    var reviewLines: [ReceiptTextLine]
}

enum ReceiptImportError: LocalizedError, Sendable {
    case noImage
    case noText
    case cameraUnavailable
    case cameraPermissionDenied

    var errorDescription: String? {
        switch self {
        case .noImage: "Tidak ada gambar struk yang dapat diproses."
        case .noText: "Teks struk tidak terbaca. Coba scan ulang dengan cahaya lebih baik atau isi manual."
        case .cameraUnavailable: "Document scanner tidak tersedia di perangkat ini. Gunakan foto dari galeri."
        case .cameraPermissionDenied: "Akses kamera ditolak. Aktifkan di Settings atau gunakan foto dari galeri."
        }
    }
}
