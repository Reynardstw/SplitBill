import Foundation
import Vision

protocol ReceiptImporter: Sendable {
    func importReceipt(from pages: [Data]) async throws -> ReceiptDraft
}

actor VisionReceiptImporter: ReceiptImporter {
    private let parser: ReceiptParser

    init(parser: ReceiptParser = .init()) {
        self.parser = parser
    }

    func importReceipt(from pages: [Data]) async throws -> ReceiptDraft {
        guard !pages.isEmpty else { throw ReceiptImportError.noImage }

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
                return ReceiptTextLine(
                    text: candidate.string,
                    confidence: candidate.confidence,
                    page: page,
                    boundingBox: observation.boundingBox.cgRect
                )
            })
        }
        guard !lines.isEmpty else { throw ReceiptImportError.noText }
        #if DEBUG
        for (index, line) in lines.enumerated() {
            print("[ReceiptOCR] \(index): \(line.text) (confidence: \(line.confidence), box: \(line.boundingBox))")
        }
        #endif
        return parser.parse(lines: lines)
    }

}
