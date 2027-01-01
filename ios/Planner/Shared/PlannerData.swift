import Foundation

/// The parts of the Tempo data the widgets show. Follows the page's own rules
/// (occ, evMap, hStreak in iphone.html) so both show the same thing.
struct PlannerData {
    struct Item: Identifiable {
        let id, title: String
        let project, date: String?
        let isMilestone, done: Bool
        let tag, rep: String
        let doneAt: Double
    }
    struct Event {
        let id, title, tag, day: String
        let color: Int
        let days: Int
        var when: String { days == 0 ? "hôm nay" : days < 0 ? "đã qua \(-days) ngày" : "\(days) ngày nữa" }
    }

    let updatedAt: Double
    let items: [Item]
    let projects: [(id: String, name: String)]
    private let projectColors: [String: Int]
    private let focus: [String: [(at: Int, minutes: Int)]]

    static let palette = [0xff6b2c, 0xe7b75f, 0xe0798a, 0x7fb2e5, 0x8fcfa8, 0xb8a1e6]
    static let tagColors = ["o": 0xff6b2c, "r": 0xf2645f, "b": 0xee7fb0, "g": 0x56c98a]

    /// `waiting` holds tasks added by a shortcut or the watch, and `marks` tasks ticked on the watch,
    /// that are not in the synced data yet.
    init?(json: Data, waiting: [[String: Any]] = [], marks: [String: TaskInbox.Mark] = [:]) {
        guard let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any] else { return nil }
        updatedAt = (root["updatedAt"] as? NSNumber)?.doubleValue ?? 0
        var colors: [String: Int] = [:], names: [(id: String, name: String)] = []
        for case let p as [String: Any] in root["projects"] as? [Any] ?? [] {
            guard let id = p["id"] as? String else { continue }
            let index = max(0, (p["color"] as? NSNumber)?.intValue ?? 0)
            names.append((id, p["name"] as? String ?? ""))
            colors[id] = Self.palette[index % Self.palette.count]
        }
        projectColors = colors
        projects = names
        let saved = root["tasks"] as? [Any] ?? []
        let known = Set(saved.compactMap { ($0 as? [String: Any])?["id"] as? String })
        let extra = waiting.filter { !known.contains($0["id"] as? String ?? "") }
        items = (saved + extra as [Any]).compactMap { any in
            guard let t = any as? [String: Any], let id = t["id"] as? String else { return nil }
            let day = t["date"] as? String, mark = marks[id]
            return Item(id: id, title: t["title"] as? String ?? "", project: t["projectId"] as? String,
                        date: day?.count == 10 ? day : nil, isMilestone: t["kind"] as? String == "m",
                        done: mark?.done ?? (t["done"] as? Bool ?? false), tag: t["tag"] as? String ?? "",
                        rep: t["rep"] as? String ?? "", doneAt: mark.map { $0.done ? $0.at : 0 } ?? (t["da"] as? NSNumber)?.doubleValue ?? 0)
        }
        focus = (root["flog"] as? [String: Any] ?? [:]).mapValues { day in
            (day as? [Any] ?? []).compactMap { $0 as? [String: Any] }.map {
                (($0["at"] as? NSNumber)?.intValue ?? 0, ($0["m"] as? NSNumber)?.intValue ?? 0)
            }
        }
    }

    func color(of item: Item) -> Int? { item.project.flatMap { projectColors[$0] } }

    func sessions(on day: String) -> [(at: Int, minutes: Int)] { focus[day] ?? [] }

    // MARK: Tasks

    func open(on day: String) -> [Item] { items.filter { !$0.isMilestone && !$0.done && $0.date == day } }
    /// Finished tasks of that day, and older ones that were finished on it.
    func finished(on day: String) -> [Item] {
        items.filter { !$0.isMilestone && $0.done
            && ($0.date == day || $0.doneAt > 0 && Day.key(Date(timeIntervalSince1970: $0.doneAt / 1000)) == day) }
    }
    func total(on day: String) -> Int { items.filter { !$0.isMilestone && $0.date == day }.count }
    func overdue(before day: String) -> [Item] {
        items.filter { !$0.isMilestone && !$0.done && ($0.date ?? day) < day }.sorted { $0.date! > $1.date! }
    }

    // MARK: Milestones, giỗ, birthdays and holidays

    private static let holidays = [("01-01", "Tết Dương lịch"), ("02-14", "Valentine"), ("03-08", "Quốc tế Phụ nữ"),
        ("03-14", "Valentine Trắng"), ("04-30", "Giải phóng miền Nam"), ("05-01", "Quốc tế Lao động"),
        ("09-02", "Quốc khánh"), ("10-20", "Phụ nữ Việt Nam"), ("12-24", "Giáng sinh")]
    private static let lunarHolidays = [(1, 1, "Tết Nguyên Đán"), (15, 1, "Rằm tháng Giêng"), (10, 3, "Giỗ Tổ Hùng Vương"),
        (15, 4, "Lễ Phật đản"), (5, 5, "Tết Đoan ngọ"), (15, 7, "Vu Lan"), (15, 8, "Trung thu"), (23, 12, "Ông Công Ông Táo")]

    /// Everything coming up in the next `span` days, soonest first.
    func events(from today: String, span: Int = 400) -> [Event] {
        let end = Day.add(today, span), years = (Int(today.prefix(4))! - 1)...(Int(end.prefix(4))! + 1)
        var out: [Event] = []
        func push(_ id: String, _ title: String, _ tag: String, _ day: String?, _ color: Int) {
            guard let day, day >= today, day <= end else { return }
            out.append(Event(id: id, title: title, tag: tag, day: day, color: color, days: Day.between(today, day)))
        }
        for item in items where item.isMilestone {
            guard let first = item.date else { continue }
            let tag = item.tag.isEmpty ? "o" : item.tag
            let color = (tag == "o" ? color(of: item) : nil) ?? Self.tagColors[tag] ?? Self.palette[0]
            if item.rep.isEmpty { push(item.id, item.title, tag, first, color); continue }
            let lunar = item.rep == "l" ? Lunar.of(first) : nil
            for year in years {
                let day: String?
                if let lunar { day = Lunar.key(lunar.day, lunar.month, year) } else {
                    let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
                    let md = first.hasSuffix("02-29") && !leap ? "02-28" : String(first.suffix(5))
                    day = "\(year)-\(md)"
                }
                if let day, day >= first { push(item.id, item.title, tag, day, color) }
            }
        }
        for year in years {
            for (md, name) in Self.holidays { push("holiday " + name, name, "g", "\(year)-\(md)", Self.tagColors["g"]!) }
            for (d, m, name) in Self.lunarHolidays { push("holiday " + name, name, "g", Lunar.key(d, m, year), Self.tagColors["g"]!) }
        }
        return out.sorted { $0.day == $1.day ? $0.tag > $1.tag : $0.day < $1.day }
    }

    // MARK: Countdown

    /// Days a countdown can be set to, each once: milestones, then giỗ and birthdays, then holidays.
    func choices(from today: String) -> [Event] {
        var seen = Set<String>()
        let all = events(from: today, span: 1500).filter { seen.insert($0.id).inserted }
        return all.filter { $0.tag == "o" } + all.filter { $0.tag == "r" || $0.tag == "b" } + all.filter { $0.tag == "g" }
    }

    /// The next time this day comes. A milestone that is over is still returned, with negative days.
    func event(_ id: String, from today: String) -> Event? {
        if let next = events(from: today, span: 1500).first(where: { $0.id == id }) { return next }
        guard let item = items.first(where: { $0.id == id && $0.isMilestone }), let day = item.date else { return nil }
        let tag = item.tag.isEmpty ? "o" : item.tag
        return Event(id: id, title: item.title, tag: tag, day: day, color: color(of: item) ?? Self.palette[0],
                     days: Day.between(today, day))
    }

    func nextEvent(from today: String) -> Event? {
        let all = events(from: today)
        return all.first { $0.tag == "o" } ?? all.first
    }

    // MARK: Rhythm

    private func doneByDay() -> [String: Int] {
        var by: [String: Int] = [:]
        for item in items where item.done && !item.isMilestone {
            let day = item.doneAt > 0 ? Day.key(Date(timeIntervalSince1970: item.doneAt / 1000)) : item.date
            if let day { by[day, default: 0] += 1 }
        }
        return by
    }

    func rhythm(today: String) -> (streak: Int, doneToday: Bool, week: [(day: String, done: Int)], focus: Int) {
        let by = doneByDay(), doneToday = by[today] != nil
        var streak = 0, day = doneToday ? today : Day.add(today, -1)
        while by[day] != nil { streak += 1; day = Day.add(day, -1) }
        let days = (-6...0).map { Day.add(today, $0) }
        return (streak, doneToday, days.map { ($0, by[$0] ?? 0) }, days.reduce(0) { $0 + sessions(on: $1).reduce(0) { $0 + $1.minutes } })
    }
}

/// Days as "yyyy-MM-dd" text, the way the data stores them.
enum Day {
    static let calendar = Calendar(identifier: .gregorian)
    static let names = ["Chủ nhật", "Thứ hai", "Thứ ba", "Thứ tư", "Thứ năm", "Thứ sáu", "Thứ bảy"]
    static let short = ["CN", "T2", "T3", "T4", "T5", "T6", "T7"]

    static func key(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    static func parts(_ key: String) -> (y: Int, m: Int, d: Int) {
        let p = key.split(separator: "-").map { Int($0) ?? 1 }
        return p.count == 3 ? (p[0], p[1], p[2]) : (2000, 1, 1)
    }
    static func date(_ key: String) -> Date {
        let p = parts(key)
        return calendar.date(from: DateComponents(year: p.y, month: p.m, day: p.d, hour: 12)) ?? .now
    }
    static func add(_ key: String, _ n: Int) -> String { self.key(calendar.date(byAdding: .day, value: n, to: date(key))!) }
    static func between(_ a: String, _ b: String) -> Int {
        Int((date(b).timeIntervalSince(date(a)) / 86400).rounded())
    }
    static func weekday(_ key: String) -> Int { calendar.component(.weekday, from: date(key)) - 1 }
    static func label(_ key: String) -> String { let p = parts(key); return "\(short[weekday(key)]) \(p.d)/\(p.m)" }
}
