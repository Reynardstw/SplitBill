import Foundation

struct AuthCredentials: Codable, Sendable {
    let accessToken: String
    let accessTokenExpiresAt: Date
    let refreshToken: String
    let refreshTokenExpiresAt: Date

    init(response: AuthResponse) {
        self.accessToken = response.accessToken
        self.accessTokenExpiresAt = response.accessTokenExpiresAt
        self.refreshToken = response.refreshToken
        self.refreshTokenExpiresAt = response.refreshTokenExpiresAt
    }
}

protocol TokenStore: Sendable {
    func load() async throws -> AuthCredentials?
    func save(_ credentials: AuthCredentials) async throws
    func clear() async throws
}
