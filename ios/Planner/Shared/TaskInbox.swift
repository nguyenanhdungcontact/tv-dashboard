import Foundation

/// Changes the synced data from outside the page: adds tasks (Shortcuts, the Action button, the watch) and
/// ticks them (the watch). The write is conditional: if anything changed since the read, the server refuses it
/// and we read again, so nothing made on another device can be overwritten. Changes that cannot be sent wait here.
/// When a ticked task was also edited elsewhere in the meantime, the edit wins and the tick is dropped.
/// Nothing here ever removes a task. Focus sessions finished on the watch go the same way. The page keeps only one
/// side when two devices log a session on the same day, so sent sessions are kept a week and added back if missing.
enum TaskInbox {
    struct Mark: Codable, Equatable {
        let done: Bool
        let at: Double
        /// The task as this device last saw it, to notice edits made elsewhere. Nil while the task itself is unsent.
        var seen: String?
    }

    struct Session: Codable, Equatable {
        let day: String
        let minutes: Int
        let task: String?
        /// When it ended, in milliseconds. Identifies the session.
        let at: Int
        var sent = false
        /// The minutes were added to the task itself; adding the session back must not add them twice.
        var credited = false
    }

    private static let addsKey = "inbox", marksKey = "marks", sessionsKey = "sessions"
    private static let lock = NSLock()

    static var waiting: [[String: Any]] {
        SharedStore.defaults?.array(forKey: addsKey) as? [[String: Any]] ?? []
    }
    static var marks: [String: Mark] {
        SharedStore.defaults?.data(forKey: marksKey).flatMap { try? JSONDecoder().decode([String: Mark].self, from: $0) } ?? [:]
    }

    static var sessions: [Session] {
        SharedStore.defaults?.data(forKey: sessionsKey).flatMap { try? JSONDecoder().decode([Session].self, from: $0) } ?? []
    }
    static var unsent: Int { waiting.count + marks.count + sessions.filter { !$0.sent }.count }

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

    static func queue(session: Session) {
        lock.withLock { if !sessions.contains(where: { $0.at == session.at }) { save(sessions + [session]) } }
    }

    /// Compares with what the server holds now: a session another device's sync dropped is sent again.
    static func recheck(_ server: PlannerData) {
        lock.withLock {
            let old = sessions
            let new = old.filter { !$0.sent || Double($0.at) > now - 7 * 86_400_000 }.map { session in
                var session = session
                if session.sent, !server.sessions(on: session.day).contains(where: { $0.at == session.at }) { session.sent = false }
                return session
            }
            if new != old { save(new) }
        }
    }

    @discardableResult
    static func send() async -> Bool {
        let adds = waiting, marks = marks, focus = sessions.filter { !$0.sent }
        guard !adds.isEmpty || !marks.isEmpty || !focus.isEmpty else { return true }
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
            var log = root["flog"] as? [String: Any] ?? [:]
            for session in focus {
                let day = log[session.day] as? [Any] ?? []
                guard !day.contains(where: { (($0 as? [String: Any])?["at"] as? NSNumber)?.intValue == session.at }) else { continue }
                var entry: [String: Any] = ["m": session.minutes, "at": session.at]
                entry["id"] = session.task
                log[session.day] = day + [entry]
                changed = true
                if !session.credited, let i = all.firstIndex(where: { ($0 as? [String: Any])?["id"] as? String == session.task }),
                   session.task != nil, var task = all[i] as? [String: Any] {
                    task["fm"] = ((task["fm"] as? NSNumber)?.intValue ?? 0) + session.minutes
                    all[i] = task
                }
            }
            if !changed { return settle(adds, marks, focus, all) }
            if !focus.isEmpty { root["flog"] = log }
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
                return settle(adds, marks, focus, all)
            }
            if status != 412 { return false }
        }
        return false
    }

    /// Forgets what was sent. A task ticked again in the meantime keeps its newer mark, now measured against `tasks`.
    private static func settle(_ adds: [[String: Any]], _ sent: [String: Mark], _ focus: [Session], _ tasks: [Any]) -> Bool {
        lock.withLock {
            if !focus.isEmpty {
                let ends = Set(focus.map(\.at))
                save(sessions.map { var s = $0; if ends.contains(s.at) { s.sent = true; s.credited = true }; return s })
            }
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

    private static func save(_ sessions: [Session]) {
        SharedStore.defaults?.set(try? JSONEncoder().encode(sessions), forKey: sessionsKey)
    }

    private static var now: Double { (Date.now.timeIntervalSince1970 * 1000).rounded() }
}
