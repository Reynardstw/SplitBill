import Vapor

struct APIErrorResponse: Content {
    let error: APIErrorBody
}

struct APIErrorBody: Content {
    let code: String
    let message: String
}

struct APIError: Error, Sendable {
    let status: HTTPResponseStatus
    let code: String
    let message: String

    static let invalidCredentials = APIError(
        status: .unauthorized,
        code: "invalid_credentials",
        message: "Email atau password salah."
    )

    static let unauthorized = APIError(
        status: .unauthorized,
        code: "unauthorized",
        message: "Autentikasi diperlukan."
    )

    static let invalidRefreshToken = APIError(
        status: .unauthorized,
        code: "invalid_refresh_token",
        message: "Refresh token tidak valid atau sudah kedaluwarsa."
    )

    static let rateLimited = APIError(
        status: .tooManyRequests,
        code: "rate_limited",
        message: "Terlalu banyak percobaan. Coba lagi nanti."
    )
}
