import SwiftUI

@main
struct HolyDiaryApp: App {
    @StateObject private var appViewModel = AppViewModel()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        SessionKeepAliveManager.shared.register()
    }

    var body: some Scene {
        WindowGroup {
            RootView(viewModel: appViewModel)
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                SessionKeepAliveManager.shared.scheduleNextRefresh()
            }
        }
    }
}