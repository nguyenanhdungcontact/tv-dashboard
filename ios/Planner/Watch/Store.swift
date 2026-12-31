import SwiftUI
import WatchKit
import WidgetKit

/// The watch talks to the synced data itself, so it works without the iPhone nearby.
@MainActor @Observable
final class Store {
    private(set) var data = SharedStore.local()
    private(set) var offline = false
    @ObservationIgnored private var edits = 0
    @ObservationIgnored private var offered: [String] = []

    var waiting: Int { _ = data; return TaskInbox.waiting.count + TaskInbox.marks.count }

    func refresh() async {
        let start = edits
        if SharedStore.remote == nil { await findRemote() }
        await TaskInbox.send()
        var ok = false
        if let url = SharedStore.remote,
           let (json, response) = try? await URLSession.shared.data(
            for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)),
           (response as? HTTPURLResponse)?.statusCode == 200, PlannerData(json: json) != nil {
            ok = true
            // A tap made while this was loading starts its own refresh; this answer may be older than that tap.
            guard start == edits else { return }
            SharedStore.save(json: String(decoding: json, as: UTF8.self))
        }
        offline = !ok
        show()
    }

    func set(_ item: PlannerData.Item, done: Bool) {
        TaskInbox.queue(done: done, id: item.id)
        WKInterfaceDevice.current().play(done ? .success : .click)
        edited()
    }

    func add(_ text: String) {
        let title = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        TaskInbox.queue(title: title, day: Day.key(.now), project: nil)
        WKInterfaceDevice.current().play(.success)
        edited()
    }

    /// Opens the system's input screen, which starts on dictation when there are no suggestions.
    func dictate() {
        Task {
            for _ in 0..<20 {  // right after launch the screen may not be ready yet
                if let screen = WKApplication.shared().visibleInterfaceController {
                    screen.presentTextInputController(withSuggestions: nil, allowedInputMode: .plain) { result in
                        if let text = result?.first as? String { self.add(text) }
                    }
                    return
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private func edited() {
        edits += 1
        show()
        Task { await refresh() }
    }

    private func show() {
        withAnimation { data = SharedStore.local() }
        WidgetCenter.shared.reloadAllTimelines()
        // The watch face lists one countdown per milestone, so tell it when they change.
        let now = data?.choices(from: Day.key(.now)).map { $0.id + $0.title } ?? []
        if now != offered { offered = now; WidgetCenter.shared.invalidateConfigurationRecommendations() }
    }

    /// The published page names the synced data's address; the watch reads it from there once.
    private func findRemote() async {
        let page = URL(string: "https://nguyenanhdungcontact.github.io/tv-dashboard/tempo/iphone.html")!
        guard let (data, _) = try? await URLSession.shared.data(from: page) else { return }
        let html = String(decoding: data, as: UTF8.self)
        guard let base = html.firstMatch(of: /FB='(https:\/\/[a-z0-9.-]+\.firebasedatabase\.app)'/)?.1,
              var code = html.firstMatch(of: /FBDEF='([a-z0-9-]+)'/)?.1 else { return }
        #if targetEnvironment(simulator)
        if let test = SharedStore.testStore { code = Substring(test) }
        #endif
        SharedStore.save(remote: "\(base)/sync/\(code)/tempo.json")
    }
}
