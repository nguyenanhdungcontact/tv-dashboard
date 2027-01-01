import Foundation

/// The app's latest data, kept where the widgets and shortcuts can read it.
enum SharedStore {
    static let defaults = UserDefaults(suiteName: "group.com.nguyenanhdung.planner")

    static func save(json: String) { defaults?.set(json, forKey: "state") }
    static func save(remote: String) { defaults?.set(remote, forKey: "remote") }

    static var remote: URL? {
        defaults?.string(forKey: "remote").flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil }
    }

    #if targetEnvironment(simulator)
    /// The store given in PLANNER_TEST_STORE, remembered for launches from the Home Screen or a widget.
    static var testStore: String? {
        if let name = ProcessInfo.processInfo.environment["PLANNER_TEST_STORE"] { defaults?.set(name, forKey: "testStore") }
        return defaults?.string(forKey: "testStore")
    }
    #endif

    static func local() -> PlannerData? {
        defaults?.string(forKey: "state").flatMap { PlannerData(json: Data($0.utf8), waiting: TaskInbox.waiting, marks: TaskInbox.marks) }
    }

    /// The newer of the app's copy and the synced copy, so edits made on the web show up too.
    static func latest() async -> PlannerData? {
        await TaskInbox.send()
        let mine = local()
        guard let url = remote,
              let (data, response) = try? await URLSession.shared.data(
                for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let theirs = PlannerData(json: data, waiting: TaskInbox.waiting, marks: TaskInbox.marks) else { return mine }
        TaskInbox.recheck(theirs)
        guard let mine, mine.updatedAt >= theirs.updatedAt else { return theirs }
        return mine
    }
}
