import SwiftUI
import UserNotifications
import WatchKit

@main
struct PlannerWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: Delegate
    @State private var store = Store()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            TabView(selection: $store.tab) {
                DayView(store: store).tag(Store.Tab.day)
                FocusView(store: store, style: .ticks).tag(Store.Tab.ticks)
                FocusView(store: store, style: .orbit).tag(Store.Tab.orbit)
            }
            .tabViewStyle(.page)
            .tint(.accent)
            .onOpenURL { url in
                switch url.host() {
                case "add": store.tab = .day; store.dictate()
                case "focus":
                    store.tab = .focus
                    if url.path() == "/start" { store.startFocus() }
                default: break
                }
            }
            .task(id: phase) {
                while phase == .active, !Task.isCancelled {
                    await store.refresh()
                    try? await Task.sleep(for: .seconds(20))
                }
            }
            .task(id: [store.timer.end, phase == .active ? .distantPast : nil]) {
                store.settleFocus()
                store.keepOpen()
                guard let end = store.timer.end else { return }
                try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow) + 0.05))
                if !Task.isCancelled { store.settleFocus() }
            }
        }
    }
}

final class Delegate: NSObject, WKApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching() { UNUserNotificationCenter.current().delegate = self }

    /// On screen the app taps the wrist itself.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions {
        await MainActor.run { WKApplication.shared().applicationState == .active ? [] : [.banner, .sound] }
    }
}
