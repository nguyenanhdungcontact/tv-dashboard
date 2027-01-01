import SwiftUI
import UserNotifications
import WatchKit
import WidgetKit

/// The watch talks to the synced data itself, so it works without the iPhone nearby.
@MainActor @Observable
final class Store {
    private(set) var data = SharedStore.local()
    private(set) var offline = false
    private(set) var timer = FocusTimer.current
    /// The session that just ended, until it is dismissed.
    private(set) var finished: FocusTimer?
    var tab = FocusTimer.current.idle ? Tab.day : .focus {
        didSet { if tab != .day { UserDefaults.standard.set(tab.rawValue, forKey: "focusStyle") } }
    }
    /// The day, then one page for each look of the focus dial.
    enum Tab: String {
        case day, ticks, orbit
        /// The look used last.
        static var focus: Tab { UserDefaults.standard.string(forKey: "focusStyle").flatMap(Tab.init) ?? .ticks }
    }
    @ObservationIgnored private var edits = 0
    @ObservationIgnored private let stayOpen = StayOpen()
    @ObservationIgnored private var offered: [String] = []

    var waiting: Int { _ = data; return TaskInbox.unsent }

    func refresh() async {
        let start = edits
        if SharedStore.remote == nil { await findRemote() }
        await TaskInbox.send()
        var ok = false
        if let url = SharedStore.remote,
           let (json, response) = try? await URLSession.shared.data(
            for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)),
           (response as? HTTPURLResponse)?.statusCode == 200, let theirs = PlannerData(json: json) {
            ok = true
            TaskInbox.recheck(theirs)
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

    // MARK: Focus

    /// Minutes and sessions logged today, including ones not sent yet.
    var focusToday: (count: Int, minutes: Int) {
        let today = Day.key(.now), synced = data?.sessions(on: today) ?? [], known = Set(synced.map(\.at))
        let all = synced.map(\.minutes) + TaskInbox.sessions.filter { $0.day == today && !known.contains($0.at) }.map(\.minutes)
        return (all.count, all.reduce(0, +))
    }

    func pick(minutes: Int) { if timer.idle, timer.minutes != minutes { change { $0.minutes = minutes } } }
    func pick(task: PlannerData.Item?) { change { $0.task = task?.id; $0.title = task?.title } }

    func startFocus() {
        settleFocus()
        finished = nil
        guard !timer.running else { return }
        change { $0.start() }
        WKInterfaceDevice.current().play(.start)
        announceEnd()
    }
    func pauseFocus() {
        settleFocus()
        guard timer.running else { return }
        change { $0.pause() }
        WKInterfaceDevice.current().play(.stop)
        announceEnd()
    }
    func resetFocus() {
        change { $0.reset() }
        WKInterfaceDevice.current().play(.click)
        announceEnd()
    }
    /// Whole minutes focused so far in this session.
    var focusedMinutes: Int { timer.idle ? 0 : Int((timer.total - timer.remaining(at: .now)) / 60) }

    /// Ends the session now and logs the minutes done. Under a minute there is nothing to log.
    func finishFocusEarly() {
        settleFocus()
        guard !timer.idle else { return }
        var done = timer
        done.minutes = focusedMinutes
        resetFocus()
        guard done.minutes > 0 else { return }
        TaskInbox.queue(session: .init(day: Day.key(.now), minutes: done.minutes, task: done.task,
                                       at: Int((Date.now.timeIntervalSince1970 * 1000).rounded())))
        withAnimation { finished = done }
        WKInterfaceDevice.current().play(.success)
        edited()
    }
    func dismissFinished(taskDone: Bool = false) {
        if taskDone, let id = finished?.task, let item = data?.items.first(where: { $0.id == id }) {
            set(item, done: true)
            pick(task: nil)
        }
        withAnimation { finished = nil }
    }

    func keepOpen() { stayOpen.update(running: timer.running) }

    /// Logs a session whose time is up. The watch face may have logged it already; then only the screen catches up.
    func settleFocus() {
        let before = timer
        let logged = FocusTimer.settle() != nil
        timer = .current
        guard let end = before.end, end <= .now, !timer.running else { return }
        withAnimation { finished = before }
        keepOpen()
        if Date.now.timeIntervalSince(end) < 5, WKApplication.shared().applicationState == .active {
            WKInterfaceDevice.current().play(.notification)
        }
        if logged { edited() }
    }

    private func change(_ edit: (inout FocusTimer) -> Void) {
        var next = FocusTimer.current
        edit(&next)
        FocusTimer.current = next
        withAnimation { timer = next }
        keepOpen()
        WidgetCenter.shared.reloadTimelines(ofKind: "focus")
    }

    /// The system taps the wrist at the end, also when the app is closed.
    private func announceEnd() {
        let center = UNUserNotificationCenter.current(), id = "focus-end"
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard let end = timer.end else { return }
        let content = UNMutableNotificationContent()
        content.title = "Xong \(timer.minutes) phút tập trung"
        content.body = timer.title ?? "Nghỉ một chút nhé."
        content.sound = .default
        Task {
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            let seconds = end.timeIntervalSinceNow
            guard seconds > 0, FocusTimer.current.end == end else { return }
            try? await center.add(UNNotificationRequest(
                identifier: id, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)))
        }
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
        if timer.idle, let id = timer.task, let data, data.items.first(where: { $0.id == id })?.done ?? true { pick(task: nil) }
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
