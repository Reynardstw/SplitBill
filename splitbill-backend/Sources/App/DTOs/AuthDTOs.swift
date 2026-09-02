import Fluent
import Vapor

struct RegisterRequest: Content {
    let email: String
    let password: String
    let displayName: String
}

struct LoginRequest: Content {
    let email: String
    let password: String
}

struct RefreshRequest: Content {
    let refreshToken: String
}

struct LogoutRequest: Content {
    let refreshToken: String
}

struct AuthResponse: Content {
    let user: UserResponse
    let accessToken: String
    let accessTokenExpiresAt: Date
    let refreshToken: String
    let refreshTokenExpiresAt: Date
}

struct UserResponse: Content {
    let id: UUID
    let email: String
    let displayName: String
    let createdAt: Date?

    init(user: User) throws {
        self.id = try user.requireID()
        self.email = user.email
        self.displayName = user.displayName
        self.createdAt = user.createdAt
    }
}
