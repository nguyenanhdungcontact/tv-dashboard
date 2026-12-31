import SwiftUI

@main
struct PlannerWatchApp: App {
    @State private var store = Store()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            DayView(store: store)
                .tint(.accent)
                .onOpenURL { if $0.host() == "add" { store.dictate() } }
                .task(id: phase) {
                    while phase == .active, !Task.isCancelled {
                        await store.refresh()
                        try? await Task.sleep(for: .seconds(20))
                    }
                }
        }
    }
}
