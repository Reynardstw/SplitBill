import Foundation

struct APIError: LocalizedError, Sendable, Equatable {
    let statusCode: Int?
    let code: String
    let message: String

    var errorDescription: String? { message }

    static let invalidResponse = APIError(
        statusCode: nil,
        code: "invalid_response",
        message: "Respons server tidak valid."
    )
}

struct APIErrorEnvelope: Decodable, Sendable {
    let error: APIErrorBody
}

struct APIErrorBody: Decodable, Sendable {
    let code: String
    let message: String
}
