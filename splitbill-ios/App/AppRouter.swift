import Foundation
import Observation

enum AppRoute: Hashable {
    case friends
    case group(UUID)
    case expense(UUID)
}

@MainActor
@Observable
final class AppRouter {
    var path: [AppRoute] = []

    func navigate(to route: AppRoute) {
        path.append(route)
    }

    func reset() {
        path.removeAll()
    }
}
