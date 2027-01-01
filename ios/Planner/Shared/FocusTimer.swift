import Foundation

/// The watch's focus countdown. Kept in the App Group, so the app and the watch face show the same one and it
/// keeps going while the app is closed. Only finished sessions reach the synced data: the page logs any running
/// timer it finds there by itself, so sharing a running one would count it twice.
struct FocusTimer: Codable, Equatable {
    static let choices = [15, 25, 50, 90]

    var minutes = 25
    var task: String?
    var title: String?
    /// Seconds in the whole session, set when it starts.
    var length: Double?
    /// Set while running.
    var end: Date?
    /// Seconds left, set while paused.
    var left: Double?

    var running: Bool { end != nil }
    var paused: Bool { left != nil }
    var idle: Bool { !running && !paused }
    var total: Double { length ?? Double(minutes) * 60 }
    func remaining(at now: Date) -> Double { end.map { max(0, $0.timeIntervalSince(now)) } ?? left ?? total }

    mutating func start(at now: Date = .now) {
        guard !running else { return }
        if !paused { length = Self.testSeconds ?? Double(minutes) * 60 }
        end = now.addingTimeInterval(left ?? total)
        left = nil
    }
    mutating func pause(at now: Date = .now) {
        guard running else { return }
        left = max(1, remaining(at: now))
        end = nil
    }
    mutating func reset() { end = nil; left = nil; length = nil }

    static var current: FocusTimer {
        get {
            SharedStore.defaults?.data(forKey: "focusTimer").flatMap { try? JSONDecoder().decode(FocusTimer.self, from: $0) } ?? FocusTimer()
        }
        set { SharedStore.defaults?.set(try? JSONEncoder().encode(newValue), forKey: "focusTimer") }
    }

    /// Logs the session once its time is up. The app and the watch face may both get here; the end time identifies it.
    @discardableResult
    static func settle(at now: Date = .now) -> FocusTimer? {
        let timer = current
        guard let end = timer.end, end <= now else { return nil }
        TaskInbox.queue(session: .init(day: Day.key(end), minutes: timer.minutes, task: timer.task,
                                       at: Int((end.timeIntervalSince1970 * 1000).rounded())))
        var next = timer
        next.reset()
        current = next
        return timer
    }

    private static var testSeconds: Double? {
        #if targetEnvironment(simulator)
        return Double(ProcessInfo.processInfo.environment["PLANNER_FOCUS_SECONDS"] ?? "")
        #else
        return nil
        #endif
    }

    /// "24:59", or "1:29:59" from an hour up.
    static func clock(_ seconds: Double) -> String {
        let t = Int(seconds.rounded(.up)), h = t / 3600
        return h > 0 ? String(format: "%d:%02d:%02d", h, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }
}
