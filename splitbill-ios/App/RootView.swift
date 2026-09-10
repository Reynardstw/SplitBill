import SwiftUI

struct RootView: View {
    @Environment(AppState.self) private var appState
    @Environment(AppRouter.self) private var router
    @Environment(\.appEnvironment) private var environment

    var body: some View {
        @Bindable var appState = appState
        Group {
            switch appState.phase {
            case .launching:
                ProgressView("Restoring session…")
            case .signedOut:
                AuthenticationScreen(client: environment.auth) { user in
                    appState.didAuthenticate(user)
                }
                .alert("Session Expired", isPresented: $appState.didSessionExpire) {
                    Button("OK") {}
                } message: {
                    Text("Your session has expired. Please log in again.")
                }
            case .signedIn:
                MainTabView(
                    displayName: appState.currentUser?.displayName ?? "Guest",
                    currentUserID: appState.currentUser?.id,
                    onSignOut: {
                        await appState.signOut(using: environment.auth)
                        router.reset()
                    }
                )
            }
        }
        .task {
            if case .launching = appState.phase {
                await appState.restore(using: environment.auth)
            }
        }
    }
}

private struct MainTabView: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.appEnvironment) private var environment
    let displayName: String
    let currentUserID: UUID?
    let onSignOut: @MainActor () async -> Void

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.selectedTab) {
            Tab("Home", systemImage: "house.fill", value: AppTab.home) {
                NavigationStack(path: router.path(for: .home)) {
                    HomeScreen(
                        displayName: displayName,
                        groupClient: environment.groups,
                        friendshipClient: environment.friendships,
                        expenseClient: environment.expenses,
                        meClient: environment.me,
                        receiptImporter: environment.receiptImporter
                    )
                    .navigationDestination(for: AppRoute.self) { route in destination(for: route) }
                }
            }
            Tab("Groups", systemImage: "person.3.fill", value: AppTab.groups) {
                NavigationStack(path: router.path(for: .groups)) {
                    GroupsScreen(client: environment.groups)
                        .navigationDestination(for: AppRoute.self) { route in destination(for: route) }
                }
            }
            Tab("Friends", systemImage: "person.2.fill", value: AppTab.friends) {
                NavigationStack(path: router.path(for: .friends)) {
                    FriendsScreen(client: environment.friendships)
                        .navigationDestination(for: AppRoute.self) { route in destination(for: route) }
                }
            }
            Tab("Activity", systemImage: "clock.fill", value: AppTab.activity) {
                NavigationStack(path: router.path(for: .activity)) {
                    ActivityScreen(meClient: environment.me)
                        .navigationDestination(for: AppRoute.self) { route in destination(for: route) }
                }
            }
            Tab("Profile", systemImage: "person.crop.circle.fill", value: AppTab.profile) {
                NavigationStack(path: router.path(for: .profile)) {
                    ProfilePlaceholderScreen(displayName: displayName, onSignOut: onSignOut)
                }
            }
        }
    }

    @ViewBuilder
    private func destination(for route: AppRoute) -> some View {
        switch route {
        case .friends:
            FriendsScreen(client: environment.friendships)
        case .group(let id):
            GroupDetailScreen(
                groupID: id,
                currentUserID: currentUserID,
                groupClient: environment.groups,
                expenseClient: environment.expenses,
                friendshipClient: environment.friendships,
                receiptImporter: environment.receiptImporter
            )
        case .expense(let id):
            ExpenseDetailScreen(expenseID: id, currentUserID: currentUserID, client: environment.expenses)
        }
    }
}

private struct ProfilePlaceholderScreen: View {
    let displayName: String
    let onSignOut: @MainActor () async -> Void

    var body: some View {

        List {
            Text(displayName).font(.headline)
            Button("Sign Out", role: .destructive) {
                Task { await onSignOut() }
            }
        }
        .navigationTitle("Profile")
    }
}
