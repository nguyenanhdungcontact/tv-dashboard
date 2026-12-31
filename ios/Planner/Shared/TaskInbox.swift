import Foundation

/// Changes the synced data from outside the page: adds tasks (Shortcuts, the Action button, the watch) and
/// ticks them (the watch). The write is conditional: if anything changed since the read, the server refuses it
/// and we read again, so nothing made on another device can be overwritten. Changes that cannot be sent wait here.
/// When a ticked task was also edited elsewhere in the meantime, the edit wins and the tick is dropped.
/// Nothing here ever removes a task.
enum TaskInbox {
    struct Mark: Codable, Equatable {
        let done: Bool
        let at: Double
        /// The task as this device last saw it, to notice edits made elsewhere. Nil while the task itself is unsent.
        var seen: String?
    }

    private static let addsKey = "inbox", marksKey = "marks"
    private static let lock = NSLock()

    static var waiting: [[String: Any]] {
        SharedStore.defaults?.array(forKey: addsKey) as? [[String: Any]] ?? []
    }
    static var marks: [String: Mark] {
        SharedStore.defaults?.data(forKey: marksKey).flatMap { try? JSONDecoder().decode([String: Mark].self, from: $0) } ?? [:]
    }

    /// Returns true once the task is in the synced data, false if it is waiting for a connection.
    static func add(title: String, day: String?, project: String?) async -> Bool {
        queue(title: title, day: day, project: project)
        return await send()
    }

    static func queue(title: String, day: String?, project: String?) {
        var task: [String: Any] = ["id": "q" + UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "").prefix(11),
                                   "title": String(title.prefix(300)), "created": Int(now), "done": false, "sample": false]
        task["date"] = day
        task["projectId"] = project
        lock.withLock { SharedStore.defaults?.set(waiting + [task], forKey: addsKey) }
    }

    static func queue(done: Bool, id: String) {
        lock.withLock {
            var all = marks
            all[id] = Mark(done: done, at: now, seen: all[id].map(\.seen) ?? savedTask(id).map(look))
            save(all)
        }
    }

    @discardableResult
    static func send() async -> Bool {
        let adds = waiting, marks = marks
        guard !adds.isEmpty || !marks.isEmpty else { return true }
        guard let url = SharedStore.remote else { return false }
        #if targetEnvironment(simulator)
        guard url.path.contains("/planner-test-") else { return false }  // never write to the real data from a test device
        #endif
        #if targetEnvironment(simulator)
        guard url.path().contains("/sync/planner-test-") else { return false }  // never write to the real data
        #endif
        for _ in 0..<5 {
            var read = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
            read.setValue("true", forHTTPHeaderField: "X-Firebase-ETag")
            guard let (data, response) = try? await URLSession.shared.data(for: read),
                  let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let etag = http.value(forHTTPHeaderField: "ETag"),
                  var root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  root["tasks"] == nil || root["tasks"] is [Any] else { return false }

            var all = root["tasks"] as? [Any] ?? []
            let known = Set(all.compactMap { ($0 as? [String: Any])?["id"] as? String })
            let new = adds.filter { !known.contains($0["id"] as? String ?? "") }
            var changed = !new.isEmpty
            all += new as [Any]
            for i in all.indices {
                guard var task = all[i] as? [String: Any], let mark = marks[task["id"] as? String ?? ""],
                      mark.seen == nil || mark.seen == look(task),
                      task["done"] as? Bool ?? false != mark.done else { continue }
                task["done"] = mark.done
                task["da"] = mark.done ? Int(mark.at) : 0
                all[i] = task
                changed = true
            }
            if !changed { return settle(adds, marks, all) }
            root["tasks"] = all
            let before = (root["updatedAt"] as? NSNumber)?.intValue ?? 0
            root["updatedAt"] = max(Int(now), before + 1)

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
                return settle(adds, marks, all)
            }
            if status != 412 { return false }
        }
        return false
    }

    /// Forgets what was sent. A task ticked again in the meantime keeps its newer mark, now measured against `tasks`.
    private static func settle(_ adds: [[String: Any]], _ sent: [String: Mark], _ tasks: [Any]) -> Bool {
        lock.withLock {
            let ids = Set(adds.compactMap { $0["id"] as? String })
            SharedStore.defaults?.set(waiting.filter { !ids.contains($0["id"] as? String ?? "") }, forKey: addsKey)
            var left = marks.filter { sent[$0.key] != $0.value }
            for case let task as [String: Any] in tasks {
                if let id = task["id"] as? String, sent[id] != nil, left[id] != nil { left[id]!.seen = look(task) }
            }
            save(left)
        }
        return true
    }

    private static func savedTask(_ id: String) -> [String: Any]? {
        guard let text = SharedStore.defaults?.string(forKey: "state"),
              let root = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return nil }
        return (root["tasks"] as? [Any])?.lazy.compactMap { $0 as? [String: Any] }.first { $0["id"] as? String == id }
    }

    /// What a person can change about a task, as comparable text.
    private static func look(_ task: [String: Any]) -> String {
        let texts = ["title", "projectId", "stageId", "date", "kind", "tag", "rep"].map { task[$0] as? String ?? "" }
        let log = (task["log"] as? [String: Any]).flatMap { try? JSONSerialization.data(withJSONObject: $0, options: .sortedKeys) }
        return (texts + ["\(task["done"] as? Bool ?? false)", log.map { String(decoding: $0, as: UTF8.self) } ?? ""])
            .joined(separator: "\u{1f}")
    }

    private static func save(_ marks: [String: Mark]) {
        SharedStore.defaults?.set(try? JSONEncoder().encode(marks), forKey: marksKey)
    }

    private static var now: Double { (Date.now.timeIntervalSince1970 * 1000).rounded() }
}
