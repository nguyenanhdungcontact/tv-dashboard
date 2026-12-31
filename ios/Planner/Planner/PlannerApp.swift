import SwiftUI

@main
struct PlannerApp: App {
    @State private var tab: String?

    var body: some Scene {
        WindowGroup {
            PlannerWebView(tab: $tab)
                .ignoresSafeArea()
                .background(Color.black.ignoresSafeArea())
                .onOpenURL { tab = $0.host() }
                .preferredColorScheme(.dark)
        }
    }
}
