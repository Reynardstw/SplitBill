@testable import App
import Testing
import Vapor
import VaporTesting

@Suite("Authentication primitives")
struct AuthenticationTests {
    @Test("Opaque tokens are random and only deterministic hashes are stored")
    func opaqueTokenHashing() {
        let first = TokenHasher.makeOpaqueToken()
        let second = TokenHasher.makeOpaqueToken()

        #expect(first != second)
        #expect(TokenHasher.hash(first) == TokenHasher.hash(first))
        #expect(TokenHasher.hash(first) != first)
        #expect(TokenHasher.hash(first).count == 64)
    }

    @Test("Rate limiter rejects attempts beyond the configured window")
    func rateLimiter() async {
        let limiter = AuthRateLimiter(maximumAttempts: 2, window: 60)
        let now = Date()

        #expect(await limiter.consume(key: "login:test", now: now))
        #expect(await limiter.consume(key: "login:test", now: now))
        #expect(await limiter.consume(key: "login:test", now: now) == false)
        #expect(await limiter.consume(key: "login:test", now: now.addingTimeInterval(61)))
    }

    @Test("Friendship pair key is independent of request direction")
    func friendshipPairKey() {
        let first = UUID()
        let second = UUID()
        let service = FriendshipService()

        #expect(service.pairKey(first, second) == service.pairKey(second, first))
    }

    @Test("API errors use the typed error envelope and status")
    func typedErrorEnvelope() async throws {
        let app = try await Application.make(.testing)
        defer { Task { try await app.asyncShutdown() } }
        app.middleware.use(APIErrorMiddleware())
        app.get("typed-error") { _ async throws -> HTTPStatus in
            throw APIError.invalidRefreshToken
        }

        try await app.testing().test(.GET, "typed-error", afterResponse: { response async throws in
            #expect(response.status == .unauthorized)
            let body = try response.content.decode(APIErrorResponse.self)
            #expect(body.error.code == "invalid_refresh_token")
        })
    }
}
