@testable import App
import Testing
import Vapor
import VaporTesting

@Suite("Health route")
struct HealthRouteTests {
    @Test("Health endpoint responds successfully")
    func health() async throws {
        let app = try await Application.make(.testing)
        do {
            try await configure(app)
            try await app.testing().test(.GET, "health") { response async in
                #expect(response.status == .ok)
            }
        } catch {
            try? await app.asyncShutdown()
            throw error
        }
        try await app.asyncShutdown()
    }
}

