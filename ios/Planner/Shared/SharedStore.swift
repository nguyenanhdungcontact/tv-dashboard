import Foundation

/// The app's latest data, kept where the widgets can read it. Widgets only ever read.
enum SharedStore {
    private static let defaults = UserDefaults(suiteName: "group.com.nguyenanhdung.planner")

    static func save(json: String) { defaults?.set(json, forKey: "state") }
    static func save(remote: String) { defaults?.set(remote, forKey: "remote") }

    static func local() -> PlannerData? {
        defaults?.string(forKey: "state").flatMap { PlannerData(json: Data($0.utf8)) }
    }

    /// The newer of the app's copy and the synced copy, so edits made on the web show up too.
    static func latest() async -> PlannerData? {
        let mine = local()
        guard let remote = defaults?.string(forKey: "remote"), let url = URL(string: remote), url.scheme == "https",
              let (data, response) = try? await URLSession.shared.data(
                for: URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let theirs = PlannerData(json: data) else { return mine }
        guard let mine, mine.updatedAt >= theirs.updatedAt else { return theirs }
        return mine
    }
}
