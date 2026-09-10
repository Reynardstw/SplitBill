import Foundation
import Observation

@MainActor
@Observable
final class AuthenticationViewModel {
    enum Mode: String, CaseIterable {
        case login = "Log In"
        case register = "Sign Up"
    }

    var mode: Mode = .login
    var email = ""
    var password = ""
    var displayName = ""
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    private let client: any AuthClient
    private let onAuthenticated: @MainActor (User) -> Void

    init(client: any AuthClient, onAuthenticated: @escaping @MainActor (User) -> Void) {
        self.client = client
        self.onAuthenticated = onAuthenticated
    }

    var canSubmit: Bool {
        email.contains("@") && password.count >= 10 && (mode == .login || displayName.count >= 2) && !isLoading
    }

    func submit() async {
        guard canSubmit else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let user: User
            switch mode {
            case .login:
                user = try await client.login(email: email, password: password)
            case .register:
                user = try await client.register(email: email, password: password, displayName: displayName)
            }
            onAuthenticated(user)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
