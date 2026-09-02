@testable import SplitBill
import Foundation
import Testing

@MainActor
@Suite("Authentication view model")
struct AuthenticationViewModelTests {
    @Test("Loading changes to success and returns the user")
    func loadingAndSuccess() async throws {
        let expected = User(id: UUID(), email: "user@test.local", displayName: "User", createdAt: nil)
        var authenticated: User?
        let model = AuthenticationViewModel(
            client: MockAuthClient(result: .success(expected), delay: .milliseconds(50)),
            onAuthenticated: { authenticated = $0 }
        )
        model.email = expected.email
        model.password = "password-123"

        let task = Task { await model.submit() }
        await Task.yield()
        #expect(model.isLoading)
        await task.value

        #expect(model.isLoading == false)
        #expect(model.errorMessage == nil)
        #expect(authenticated == expected)
    }

    @Test("Client error becomes presentation error state")
    func errorState() async {
        let model = AuthenticationViewModel(
            client: MockAuthClient(result: .failure(.invalidResponse)),
            onAuthenticated: { _ in }
        )
        model.email = "user@test.local"
        model.password = "password-123"

        await model.submit()

        #expect(model.isLoading == false)
        #expect(model.errorMessage == APIError.invalidResponse.localizedDescription)
    }
}

private struct MockAuthClient: AuthClient {
    let result: Result<User, APIError>
    var delay: Duration = .zero

    func register(email: String, password: String, displayName: String) async throws -> User {
        try await resolve()
    }

    func login(email: String, password: String) async throws -> User {
        try await resolve()
    }

    func restoreSession() async throws -> User? { try result.get() }
    func logout() async throws {}

    private func resolve() async throws -> User {
        if delay > .zero { try await ContinuousClock().sleep(for: delay) }
        return try result.get()
    }
}
