import Foundation
import Observation

@MainActor
@Observable
final class AppState {
    enum Phase: Equatable {
        case launching
        case signedOut
        case signedIn(User)
    }

    private(set) var phase: Phase = .launching

    init(startsSignedOut: Bool = false) {
        if startsSignedOut { phase = .signedOut }
    }

    var currentUser: User? {
        guard case .signedIn(let user) = phase else { return nil }
        return user
    }

    func restore(using client: any AuthClient) async {
        do {
            if let user = try await client.restoreSession() {
                phase = .signedIn(user)
            } else {
                phase = .signedOut
            }
        } catch {
            phase = .signedOut
        }
    }

    func didAuthenticate(_ user: User) {
        phase = .signedIn(user)
    }

    func signOut(using client: any AuthClient) async {
        try? await client.logout()
        phase = .signedOut
    }
}
