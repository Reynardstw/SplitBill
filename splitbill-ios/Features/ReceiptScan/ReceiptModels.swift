import CoreGraphics
import Foundation

struct ReceiptTextLine: Identifiable, Equatable, Sendable {
    let id: UUID
    let text: String
    let confidence: Float
    let page: Int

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
        case .noImage: "No receipt image available to process."
        case .noText: "Couldn't read the receipt text. Try scanning again with better lighting or enter it manually."
        case .cameraUnavailable: "Document scanner isn't available on this device. Use a photo from your library instead."
        case .cameraPermissionDenied: "Camera access denied. Enable it in Settings or use a photo from your library."
        }
    }
}
