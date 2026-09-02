import SwiftUI

@main
struct SplitBillApp: App {
    @State private var appState: AppState
    @State private var router = AppRouter()
    private let environment = AppEnvironment.live()

    init() {
        let isUITesting = ProcessInfo.processInfo.arguments.contains("--ui-testing-signed-out")
        _appState = State(initialValue: AppState(startsSignedOut: isUITesting))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appState)
                .environment(router)
                .environment(\.appEnvironment, environment)
        }
    }
}
