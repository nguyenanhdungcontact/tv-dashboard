import SwiftUI

@main
struct PlannerApp: App {
    @State private var tab: String?
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            PlannerWebView(tab: $tab)
                .ignoresSafeArea()
                .background(Color.black.ignoresSafeArea())
                .onChange(of: phase, initial: true) { if phase == .active { Task { await TaskInbox.send() } } }
                .onOpenURL { tab = $0.host() }
                .preferredColorScheme(.dark)
        }
    }
}
