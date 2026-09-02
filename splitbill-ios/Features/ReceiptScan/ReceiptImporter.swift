import CryptoKit
import Foundation
import Vision

protocol ReceiptImporter: Sendable {
    func importReceipt(from pages: [Data]) async throws -> ReceiptDraft
}

actor VisionReceiptImporter: ReceiptImporter {
    private let parser: ReceiptParser
    private var importedDigests: Set<String> = []

    init(parser: ReceiptParser = .init()) {
        self.parser = parser
    }

    func importReceipt(from pages: [Data]) async throws -> ReceiptDraft {
        guard !pages.isEmpty else { throw ReceiptImportError.noImage }
        let digest = pages.map { SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined() }.joined(separator: ":")
        guard importedDigests.insert(digest).inserted else { throw ReceiptImportError.duplicate }

        do {
            var lines: [ReceiptTextLine] = []
            for (page, data) in pages.enumerated() {
                var request = RecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.automaticallyDetectsLanguage = true
                request.usesLanguageCorrection = true
                let preferred = [Locale.Language(identifier: "id"), Locale.Language(identifier: "en")]
                request.recognitionLanguages = preferred.filter { request.supportedRecognitionLanguages.contains($0) }
                let observations = try await request.perform(on: data)
                lines.append(contentsOf: observations.compactMap { observation in
                    guard let candidate = observation.topCandidates(1).first else { return nil }
                    return ReceiptTextLine(text: candidate.string, confidence: candidate.confidence, page: page)
                })
            }
            guard !lines.isEmpty else { throw ReceiptImportError.noText }
            return parser.parse(lines: lines)
        } catch {
            importedDigests.remove(digest)
            throw error
        }
    }
}
