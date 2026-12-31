import SwiftUI
import UserNotifications
import WebKit
import WidgetKit

struct PlannerWebView: UIViewRepresentable {
    /// The tab a widget asked for; cleared once shown.
    @Binding var tab: String?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(context.coordinator, name: "tempo")
        var scripts = ["bridge"]
        #if targetEnvironment(simulator)
        scripts.insert("simulator", at: 0)  // never write to the real data from a test device
        let env = ProcessInfo.processInfo.environment
        let offline = Int(env["PLANNER_OFFLINE_SECONDS"] ?? "") ?? 0
        let testStore = env["PLANNER_TEST_STORE"] ?? ""
        config.userContentController.addUserScript(
            WKUserScript(source: "window.__offlineSeconds=\(offline);window.__testStore='\(testStore)'", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        #endif
        for name in scripts {
            let file = Bundle.main.url(forResource: name, withExtension: "js")!
            let source = try! String(contentsOf: file, encoding: .utf8)
            config.userContentController.addUserScript(
                WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }

        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .black
        web.scrollView.backgroundColor = .black
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.navigationDelegate = context.coordinator
        web.uiDelegate = context.coordinator
        #if DEBUG
        web.isInspectable = true
        #endif
        context.coordinator.start(web)
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        guard let tab else { return }
        context.coordinator.open(tab)
        DispatchQueue.main.async { self.tab = nil }
    }
}

final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler, UNUserNotificationCenterDelegate {
    private weak var web: WKWebView?
    private let focusNotification = "focus-end"

    func start(_ web: WKWebView) {
        self.web = web
        UNUserNotificationCenter.current().delegate = self
        show()
        Task { await PageStore.refresh() }
    }

    // MARK: Widgets

    private var loaded = false
    private var pendingTab: String?
    private var widgetReload: DispatchWorkItem?

    func open(_ tab: String) {
        guard ["capture", "plan", "focus", "hist"].contains(tab) else { return }
        guard loaded else { pendingTab = tab; return }
        web?.evaluateJavaScript("location.hash = '\(tab)'")
    }

    func webView(_ web: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        if let tab = pendingTab { pendingTab = nil; open(tab) }
    }

    private func reloadWidgetsSoon() {
        widgetReload?.cancel()
        let work = DispatchWorkItem { WidgetCenter.shared.reloadAllTimelines() }
        widgetReload = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    private func show() {
        loaded = false

        web?.loadSimulatedRequest(URLRequest(url: PageStore.url), responseHTML: PageStore.html())
    }

    // MARK: Messages from bridge.js

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let body = message.body as? [String: Any] else { return }
        #if targetEnvironment(simulator)
        if let log = body["log"] as? String { NSLog("[sync] %@", log) }
        #endif
        if let remote = body["remote"] as? String { SharedStore.save(remote: remote) }
        if let state = body["state"] as? String { SharedStore.save(json: state); reloadWidgetsSoon() }
        if body["online"] != nil { Task { await TaskInbox.send() } }
        if let haptic = body["haptic"] as? String {
            switch haptic {
            case "done": UINotificationFeedbackGenerator().notificationOccurred(.success)
            case "medium": UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            default: UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        }
        if let end = body["focusEnd"] as? Double {
            scheduleFocusEnd(at: end, title: body["title"] as? String ?? "", minutes: body["min"] as? Int ?? 0)
        }
    }

    /// iOS pauses the page in the background, so the end of a focus session is announced by the system.
    private func scheduleFocusEnd(at milliseconds: Double, title: String, minutes: Int) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [focusNotification])
        guard milliseconds > 0 else { return }
        center.requestAuthorization(options: [.alert, .sound]) { [focusNotification] granted, _ in
            var seconds = milliseconds / 1000 - Date().timeIntervalSince1970
            #if targetEnvironment(simulator)
            if let short = Double(ProcessInfo.processInfo.environment["PLANNER_FOCUS_SECONDS"] ?? "") { seconds = short }
            #endif
            guard granted, seconds > 1 else { return }
            let content = UNMutableNotificationContent()
            content.title = "Xong \(minutes) phút tập trung"
            content.body = title.isEmpty ? "Nghỉ một chút nhé." : title
            content.sound = .default
            center.add(UNNotificationRequest(
                identifier: focusNotification, content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)))
        }
    }

    // The page already chimes when it is on screen.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [] }

    // MARK: Navigation

    func webView(_ web: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard action.targetFrame?.isMainFrame == true, let url = action.request.url else { return .allow }
        if url.host() == PageStore.url.host(), url.path() == PageStore.url.path() {
            // The page's own refresh button adds ?v=…: fetch the published version, then show it.
            guard url.query() != nil else { return .allow }
            Task { await PageStore.refresh(); show() }
            return .cancel
        }
        if url.scheme == "about" { return .allow }
        await UIApplication.shared.open(url)
        return .cancel
    }

    func webViewWebContentProcessDidTerminate(_ web: WKWebView) { show() }

    func webView(_ web: WKWebView, createWebViewWith config: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url, ["http", "https"].contains(url.scheme) { UIApplication.shared.open(url) }
        return nil
    }

    // MARK: Page dialogs and permissions

    func webView(_ web: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        guard let presenter = web.window?.rootViewController else { return completionHandler(nil) }
        let alert = UIAlertController(title: prompt, message: nil, preferredStyle: .alert)
        alert.addTextField { $0.text = defaultText }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in completionHandler(nil) })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler(alert.textFields?.first?.text) })
        presenter.present(alert, animated: true)
    }

    func webView(_ web: WKWebView, requestDeviceOrientationAndMotionPermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(origin.host == PageStore.url.host() ? .grant : .deny)
    }
}
