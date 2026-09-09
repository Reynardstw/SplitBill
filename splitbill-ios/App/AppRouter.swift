import SwiftUI

enum AppTab: Hashable {
    case home, groups, friends, activity, profile
}

enum AppRoute: Hashable {
    case friends
    case group(UUID)
    case expense(UUID)
}

@MainActor
@Observable
final class AppRouter {
    var selectedTab: AppTab = .home
    private var paths: [AppTab: [AppRoute]] = [:]

    func navigate(to route: AppRoute) {
        paths[selectedTab, default: []].append(route)
    }

    func path(for tab: AppTab) -> Binding<[AppRoute]> {
        Binding(
            get: { self.paths[tab, default: []] },
            set: { self.paths[tab] = $0 }
        )
    }

    func reset() {
        paths.removeAll()
        selectedTab = .home
    }
}
