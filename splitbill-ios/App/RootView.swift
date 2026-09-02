import SwiftUI

struct RootView: View {
    @Environment(AppState.self) private var appState
    @Environment(AppRouter.self) private var router
    @Environment(\.appEnvironment) private var environment

    var body: some View {
        Group {
            switch appState.phase {
            case .launching:
                ProgressView("Memulihkan sesi…")
            case .signedOut:
                AuthenticationScreen(client: environment.auth) { user in
                    appState.didAuthenticate(user)
                }
            case .signedIn:
                authenticatedContent
            }
        }
        .task {
            if case .launching = appState.phase {
                await appState.restore(using: environment.auth)
            }
        }
    }

    private var authenticatedContent: some View {
        @Bindable var router = router
        return NavigationStack(path: $router.path) {
            GroupsScreen(client: environment.groups) {
                await appState.signOut(using: environment.auth)
                router.reset()
            }
            .navigationDestination(for: AppRoute.self) { route in
                switch route {
                case .friends:
                    FriendsScreen(client: environment.friendships)
                case .group(let id):
                    GroupDetailScreen(
                        groupID: id,
                        groupClient: environment.groups,
                        expenseClient: environment.expenses,
                        receiptImporter: environment.receiptImporter
                    )
                case .expense(let id):
                    ExpenseDetailScreen(expenseID: id, currentUserID: appState.currentUser?.id, client: environment.expenses)
                }
            }
        }
    }
}
