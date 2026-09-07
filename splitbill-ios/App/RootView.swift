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
            MainTabView(
                displayName: appState.currentUser?.displayName ?? "Guest",
                onSignOut: {
                    await appState.signOut(using: environment.auth)
                    router.reset()
                }
            )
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

/// Tab bar utama: Home / Groups / Friends / Activity / Profile.
private struct MainTabView: View {
    @Environment(\.appEnvironment) private var environment
    let displayName: String
    let onSignOut: @MainActor () async -> Void

    var body: some View {
        // Catatan: tab Home & Groups sengaja TIDAK dibungkus NavigationStack sendiri.
        // Keduanya push lewat `AppRouter.path` yang di-drive oleh satu NavigationStack
        // di RootView (lihat authenticatedContent), supaya navigate ke .group/.expense
        // dari tab manapun tetap konsisten pakai satu stack yang sama.
        TabView {
            Tab("Home", systemImage: "house.fill") {
                HomeScreen(
                    displayName: displayName,
                    groupClient: environment.groups,
                    friendshipClient: environment.friendships,
                    expenseClient: environment.expenses,
                    meClient: environment.me,
                    receiptImporter: environment.receiptImporter
                )
            }
            Tab("Groups", systemImage: "person.3.fill") {
                GroupsScreen(client: environment.groups, onSignOut: onSignOut)
            }
            Tab("Friends", systemImage: "person.2.fill") {
                NavigationStack {
                    FriendsScreen(client: environment.friendships)
                }
            }
            Tab("Activity", systemImage: "clock.fill") {
                ActivityScreen(meClient: environment.me)
            }
            Tab("Profile", systemImage: "person.crop.circle.fill") {
                ProfilePlaceholderScreen(displayName: displayName, onSignOut: onSignOut)
            }
        }
    }
}

private struct ProfilePlaceholderScreen: View {
    let displayName: String
    let onSignOut: @MainActor () async -> Void

    var body: some View {
        NavigationStack {
            List {
                Text(displayName).font(.headline)
                Button("Keluar", role: .destructive) {
                    Task { await onSignOut() }
                }
            }
            .navigationTitle("Profile")
        }
    }
}
