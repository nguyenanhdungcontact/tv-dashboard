import SwiftUI

@main
struct PlannerApp: App {
    var body: some Scene {
        WindowGroup {
            PlannerWebView()
                .ignoresSafeArea()
                .background(Color.black.ignoresSafeArea())
                .preferredColorScheme(.dark)
        }
    }
}
