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
        message: "Incorrect email or password."
    )

    static let unauthorized = APIError(
        status: .unauthorized,
        code: "unauthorized",
        message: "Authentication required."
    )

    static let invalidRefreshToken = APIError(
        status: .unauthorized,
        code: "invalid_refresh_token",
        message: "Refresh token is invalid or has expired."
    )

    static let rateLimited = APIError(
        status: .tooManyRequests,
        code: "rate_limited",
        message: "Too many attempts. Try again later."
    )
}
