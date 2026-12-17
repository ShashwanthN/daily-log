import SwiftUI

@main
struct DailyLogApp: App {
    @State private var store = AppStore.shared

    var body: some Scene {
        MenuBarExtra {
            MenuContent()
                .environment(store)
        } label: {
            Image(systemName: icon)
        }
        .menuBarExtraStyle(.window)

        Window("Daily Log", id: "settings") {
            SettingsView()
                .environment(store)
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)

        Window("Connect Daily Log", id: "setup") {
            ConnectionSetupView()
                .environment(store)
        }
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
    }

    private var icon: String {
        if store.needsSession { return "exclamationmark.circle" }
        return store.todayLogged ? "cup.and.saucer.fill" : "cup.and.saucer"
    }
}
