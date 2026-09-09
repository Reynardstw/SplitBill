import Fluent
import Vapor
import VaporToOpenAPI

struct AuthController: RouteCollection, Sendable {
    private let service: AuthService
    private let rateLimiter: AuthRateLimiter

    init(configuration: AuthConfiguration, rateLimiter: AuthRateLimiter = .init()) {
        self.service = .init(configuration: configuration)
        self.rateLimiter = rateLimiter
    }

    func boot(routes: any RoutesBuilder) throws {
        let auth = routes.grouped("auth")

        auth.post("register", use: register)
            .openAPI(
                summary: "Registrasi akun baru",
                description: "Buat akun baru dengan email + password, langsung dapat access & refresh token.",
                body: .type(RegisterRequest.self),
                response: .type(AuthResponse.self)
            )

        auth.post("login", use: login)
            .openAPI(
                summary: "Login",
                description: "Login pakai email + password, dibatasi rate limiter per email.",
                body: .type(LoginRequest.self),
                response: .type(AuthResponse.self)
            )

        auth.post("refresh", use: refresh)
            .openAPI(
                summary: "Refresh access token",
                description: "Tukar refresh token yang masih valid dengan pasangan access+refresh token baru.",
                body: .type(RefreshRequest.self),
                response: .type(AuthResponse.self)
            )

        let protected = auth.grouped(AccessTokenAuthenticator(), User.guardMiddleware())

        protected.post("logout", use: logout)
            .openAPI(
                summary: "Logout",
                description: "Cabut satu refresh token spesifik milik user yang sedang login.",
                body: .type(LogoutRequest.self),
                statusCode: .noContent,
                auth: .bearer()
            )

        protected.post("logout-all", use: logoutAll)
            .openAPI(
                summary: "Logout dari semua device",
                description: "Cabut semua refresh token milik user yang sedang login.",
                statusCode: .noContent,
                auth: .bearer()
            )

        protected.get("me", use: me)
            .openAPI(
                summary: "Profil user saat ini",
                response: .type(UserResponse.self),
                auth: .bearer()
            )
    }

    private func register(request: Request) async throws -> AuthResponse {
        let input = try request.content.decode(RegisterRequest.self)
        try await enforceRateLimit(key: "register:\(input.email.lowercased())")
        return try await service.register(input, on: request)
    }

    private func login(request: Request) async throws -> AuthResponse {
        let input = try request.content.decode(LoginRequest.self)
        try await enforceRateLimit(key: "login:\(input.email.lowercased())")
        return try await service.login(input, on: request)
    }

    private func refresh(request: Request) async throws -> AuthResponse {
        let input = try request.content.decode(RefreshRequest.self)
        try await enforceRateLimit(key: "refresh:\(TokenHasher.hash(input.refreshToken))")
        return try await service.refresh(input.refreshToken, on: request)
    }

    private func logout(request: Request) async throws -> HTTPStatus {
        let input = try request.content.decode(LogoutRequest.self)
        let userID = try request.auth.require(User.self).requireID()
        try await service.logout(input.refreshToken, userID: userID, on: request.db)
        return .noContent
    }

    private func logoutAll(request: Request) async throws -> HTTPStatus {
        let userID = try request.auth.require(User.self).requireID()
        try await service.logoutAll(userID: userID, on: request.db)
        return .noContent
    }

    private func me(request: Request) throws -> UserResponse {
        try .init(user: request.auth.require(User.self))
    }

    private func enforceRateLimit(key: String) async throws {
        guard await rateLimiter.consume(key: key) else {
            throw APIError.rateLimited
        }
    }
}
