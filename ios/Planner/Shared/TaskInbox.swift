import Foundation

/// Adds tasks to the synced data from outside the page (Shortcuts, the Action button).
/// The write is conditional: if anything changed since the read, the server refuses it and we read again,
/// so nothing made on another device can be overwritten. Tasks that cannot be sent wait here.
enum TaskInbox {
    private static let key = "inbox"

    static var waiting: [[String: Any]] {
        SharedStore.defaults?.array(forKey: key) as? [[String: Any]] ?? []
    }

    /// Returns true once the task is in the synced data, false if it is waiting for a connection.
    static func add(title: String, day: String?, project: String?) async -> Bool {
        let now = (Date.now.timeIntervalSince1970 * 1000).rounded()
        var task: [String: Any] = ["id": "q" + UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "").prefix(11),
                                   "title": String(title.prefix(300)), "created": Int(now), "done": false, "sample": false]
        task["date"] = day
        task["projectId"] = project
        SharedStore.defaults?.set(waiting + [task], forKey: key)
        return await send()
    }

    @discardableResult
    static func send() async -> Bool {
        let tasks = waiting
        guard !tasks.isEmpty else { return true }
        guard let url = SharedStore.remote else { return false }
        #if targetEnvironment(simulator)
        guard url.path().contains("/sync/planner-test-") else { return false }  // never write to the real data
        #endif
        for _ in 0..<5 {
            var read = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
            read.setValue("true", forHTTPHeaderField: "X-Firebase-ETag")
            guard let (data, response) = try? await URLSession.shared.data(for: read),
                  let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let etag = http.value(forHTTPHeaderField: "ETag"),
                  var root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }

            var all = root["tasks"] as? [Any] ?? []
            let known = Set(all.compactMap { ($0 as? [String: Any])?["id"] as? String })
            let new = tasks.filter { !known.contains($0["id"] as? String ?? "") }
            if new.isEmpty { return remove(tasks) }
            all += new as [Any]
            root["tasks"] = all
            let before = (root["updatedAt"] as? NSNumber)?.intValue ?? 0
            root["updatedAt"] = max(Int(Date.now.timeIntervalSince1970 * 1000), before + 1)

            guard let body = try? JSONSerialization.data(withJSONObject: root) else { return false }
            var write = URLRequest(url: url, timeoutInterval: 8)
            write.httpMethod = "PUT"
            write.httpBody = body
            write.setValue("application/json", forHTTPHeaderField: "Content-Type")
            write.setValue(etag, forHTTPHeaderField: "if-match")
            guard let (_, reply) = try? await URLSession.shared.data(for: write),
                  let status = (reply as? HTTPURLResponse)?.statusCode else { return false }
            if status == 200 {
                SharedStore.save(json: String(decoding: body, as: UTF8.self))
                return remove(tasks)
            }
            if status != 412 { return false }
        }
        return false
    }

    private static func remove(_ sent: [[String: Any]]) -> Bool {
        let ids = Set(sent.compactMap { $0["id"] as? String })
        SharedStore.defaults?.set(waiting.filter { !ids.contains($0["id"] as? String ?? "") }, forKey: key)
        return true
    }
}
