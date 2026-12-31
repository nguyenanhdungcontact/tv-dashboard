import SwiftUI
import WidgetKit

struct TodayView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    var body: some View {
        if let data = entry.data {
            let today = entry.today, open = data.open(on: today), late = data.overdue(before: today)
            let total = data.total(on: today)
            switch family {
            case .accessoryInline:
                Text(open.isEmpty ? "Hôm nay xong hết rồi" : "\(open.count) việc · \(open[0].title)")
            case .accessoryCircular:
                Gauge(value: Double(total - open.count), in: 0...Double(max(total, 1))) { Text("việc") } currentValueLabel: {
                    Text("\(open.count)")
                }.gaugeStyle(.accessoryCircular)
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text(open.isEmpty ? "Hôm nay xong hết rồi" : "\(open.count) việc hôm nay").font(.headline).widgetAccentable()
                    ForEach(open.prefix(2), id: \.id) { Text($0.title).font(.caption).lineLimit(1).privacySensitive() }
                }.frame(maxWidth: .infinity, alignment: .leading)
            case .systemMedium:
                HStack(alignment: .top, spacing: 18) {
                    dateBlock(open: open.count, total: total).frame(width: 96, alignment: .leading)
                    lines(data, open, late, limit: 5, today: today)
                }
            case .systemLarge:
                VStack(alignment: .leading, spacing: 14) {
                    HStack(alignment: .top) {
                        dateBlock(open: open.count, total: total)
                        Spacer()
                        Link(destination: URL(string: "planner://capture")!) {
                            Image(systemName: "plus").font(.system(size: 22, weight: .light)).foregroundStyle(Color.accent)
                                .frame(width: 44, height: 44, alignment: .topTrailing)
                        }
                    }.fixedSize(horizontal: false, vertical: true)
                    lines(data, open, late, limit: 6, today: today, size: 15)
                    if let next = nextDay(data, today) {
                        VStack(alignment: .leading, spacing: 7) {
                            Caps(text: next.name, color: .ink3)
                            ForEach(next.items.prefix(2), id: \.id) { TaskLine(item: $0, data: data, size: 14).opacity(0.75) }
                        }
                    }
                }
            default:
                VStack(alignment: .leading, spacing: 0) {
                    dateBlock(open: nil, total: total)
                    Spacer(minLength: 6)
                    lines(data, open, late, limit: 3, today: today, size: 12, spacing: 5)
                }
            }
        } else { Empty() }
    }

    private func dateBlock(open: Int?, total: Int) -> some View {
        let today = entry.today, lunar = Lunar.of(today)
        return VStack(alignment: .leading, spacing: 0) {
            Caps(text: Day.names[Day.weekday(today)])
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text("\(Day.parts(today).d)").number(44).foregroundStyle(Color.ink)
                if family != .systemMedium { lunarText(lunar) }
            }
            if family == .systemMedium { lunarText(lunar).padding(.bottom, 4) }
            if let open {
                Text(total == 0 ? "Không có việc" : open == 0 ? "Xong cả \(total) việc" : "Xong \(total - open)/\(total) việc")
                    .font(.system(size: 12)).foregroundStyle(Color.ink2).lineLimit(1).minimumScaleFactor(0.8)
            }
        }
    }

    private func lunarText(_ lunar: Lunar.Date) -> some View {
        Text("\(lunar.day)/\(lunar.month) âm").font(.system(size: 11)).foregroundStyle(Color.gold).lineLimit(1)
    }

    @ViewBuilder
    private func lines(_ data: PlannerData, _ open: [PlannerData.Item], _ late: [PlannerData.Item], limit: Int, today: String,
                       size: CGFloat = 13, spacing: CGFloat = 8) -> some View {
        let shown = Array((open.map { ($0, nil as Int?) } + late.map { ($0, Day.between($0.date!, today)) }).prefix(limit))
        let more = open.count + late.count - shown.count
        VStack(alignment: .leading, spacing: spacing) {
            if shown.isEmpty {
                Text("Xong hết rồi.\nNghỉ một chút nhé.").font(.system(size: size)).foregroundStyle(Color.ink2)
            }
            ForEach(shown, id: \.0.id) { TaskLine(item: $0.0, data: data, late: $0.1, size: size) }
            if more > 0 { Text("+\(more) việc nữa").font(.system(size: size - 1)).foregroundStyle(Color.ink3) }
        }
        .frame(maxWidth: .infinity, maxHeight: family == .systemSmall ? nil : .infinity, alignment: .topLeading)
    }

    private func nextDay(_ data: PlannerData, _ today: String) -> (name: String, items: [PlannerData.Item])? {
        for n in 1...14 {
            let day = Day.add(today, n), items = data.open(on: day)
            if !items.isEmpty { return (n == 1 ? "Ngày mai" : Day.label(day), items) }
        }
        return nil
    }
}

struct CountdownView: View {
    @Environment(\.widgetFamily) private var family
    let entry: CountdownEntry

    var body: some View {
        if let data = entry.data {
            let events = data.events(from: entry.today)
            let milestones = events.filter { $0.tag == "o" }
            if let hero = entry.hero {
                switch family {
                case .accessoryCircular:
                    VStack(spacing: -2) {
                        Text(hero.days == 0 ? "Nay" : "\(abs(hero.days))").font(.system(size: 26, weight: .medium))
                            .minimumScaleFactor(0.6).widgetAccentable()
                        Text(hero.days < 0 ? "đã qua" : "ngày").font(.system(size: 11))
                    }
                case .accessoryRectangular:
                    VStack(alignment: .leading, spacing: 1) {
                        Text(hero.when.prefix(1).uppercased() + hero.when.dropFirst()).font(.headline).widgetAccentable()
                        Text(hero.title).font(.caption).lineLimit(2).privacySensitive()
                    }.frame(maxWidth: .infinity, alignment: .leading)
                case .systemMedium:
                    HStack(alignment: .top, spacing: 20) {
                        big(hero).frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: 9) {
                            ForEach(Array(rest(milestones, events, hero).enumerated()), id: \.offset) { EventLine(event: $0.element) }
                        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    }
                default: big(hero)
                }
            } else {
                Text("Chưa có milestone nào sắp tới.").font(.system(size: 13)).foregroundStyle(Color.ink2)
            }
        } else { Empty() }
    }

    /// Next milestones first, then family days, so the list is never empty.
    private func rest(_ milestones: [PlannerData.Event], _ events: [PlannerData.Event], _ hero: PlannerData.Event) -> [PlannerData.Event] {
        Array((milestones + events.filter { $0.tag != "o" }).filter { $0.id != hero.id }.prefix(3))
    }

    private func big(_ e: PlannerData.Event) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(e.days == 0 ? "Nay" : "\(abs(e.days))").number(68, .thin)
                .foregroundStyle(LinearGradient(colors: [Color(rgb: 0xffb27a), .accent], startPoint: .top, endPoint: .bottom))
                .widgetAccentable()
            Text(e.days == 0 ? "là hôm nay" : e.days < 0 ? "ngày đã qua" : "ngày nữa").font(.system(size: 12)).foregroundStyle(Color.ink2)
            Spacer(minLength: 4)
            Text(e.title).font(.system(size: 15, weight: .medium)).foregroundStyle(Color.ink).lineLimit(2)
                .minimumScaleFactor(0.85).privacySensitive()
            Text(Day.label(e.day)).font(.system(size: 11)).foregroundStyle(Color.ink3)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}

struct LunarView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    var body: some View {
        let lunar = Lunar.of(entry.today)
        // Giỗ and birthdays come from Planner; holidays are known without it.
        let events = (entry.data ?? PlannerData(json: Data("{}".utf8))!).events(from: entry.today).filter { $0.tag != "o" }
        let next = events.first { $0.tag != "g" } ?? events.first
        switch family {
        case .accessoryInline:
            Text("\(lunar.day)/\(lunar.month) âm" + (next.map { " · \($0.title) \($0.days)d" } ?? ""))
        case .accessoryCircular:
            VStack(spacing: -1) {
                Text("\(lunar.day)").font(.system(size: 26, weight: .medium)).widgetAccentable()
                Text("th \(lunar.month) âm").font(.system(size: 10))
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text("\(lunar.day) tháng \(lunar.month) âm").font(.headline).widgetAccentable()
                ForEach(Array(events.prefix(2).enumerated()), id: \.offset) {
                    Text("\($0.element.title) · \($0.element.days == 0 ? "nay" : "\($0.element.days) ngày")")
                        .font(.caption).lineLimit(1).privacySensitive()
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
        default: home(lunar, events, next)
        }
    }

    private func home(_ lunar: Lunar.Date, _ events: [PlannerData.Event], _ next: PlannerData.Event?) -> some View {
        HStack(alignment: .top, spacing: 20) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    Text("\(lunar.day)").number(52).foregroundStyle(Color.gold).widgetAccentable()
                    Spacer()
                    Moon(day: lunar.day).frame(width: 30, height: 30).padding(.top, 6)
                }
                Text("tháng \(lunar.month)\(lunar.leap ? " nhuận" : "")").font(.system(size: 13)).foregroundStyle(Color.ink)
                Text(Lunar.yearName(lunar.year)).font(.system(size: 11)).foregroundStyle(Color.ink3)
                Spacer(minLength: 4)
                if family == .systemSmall, let next {
                    Text(next.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Color(rgb: next.color))
                        .lineLimit(1).minimumScaleFactor(0.8).privacySensitive()
                    Text(next.days == 0 ? "hôm nay" : "\(next.days) ngày nữa · \(Day.label(next.day))")
                        .font(.system(size: 11)).foregroundStyle(Color.ink2).lineLimit(1).minimumScaleFactor(0.8)
                } else {
                    Text(Day.label(entry.today) + " dương").font(.system(size: 11)).foregroundStyle(Color.ink2)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            if family != .systemSmall {
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(Array(events.prefix(3).enumerated()), id: \.offset) { EventLine(event: $0.element) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
    }
}

struct RhythmView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    var body: some View {
        if let data = entry.data {
            let r = data.rhythm(today: entry.today), top = max(r.week.map(\.done).max() ?? 1, 1)
            if family == .accessoryCircular {
                VStack(spacing: 0) {
                    Image(systemName: r.doneToday ? "flame.fill" : "flame").font(.system(size: 16)).widgetAccentable()
                    Text("\(r.streak)").font(.system(size: 22, weight: .medium))
                }
            } else {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(r.streak)").number(44).foregroundStyle(Color.ink)
                    Text("ngày liền").font(.system(size: 12)).foregroundStyle(Color.ink2)
                    Spacer(minLength: 0)
                    Image(systemName: "flame.fill").font(.system(size: 18))
                        .foregroundStyle(r.doneToday ? Color.accent : Color.ink3).widgetAccentable()
                }
                Text(r.doneToday ? "Hôm nay đã giữ lửa" : "Xong một việc để giữ lửa")
                    .font(.system(size: 11)).foregroundStyle(Color.ink3).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 8)
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(r.week, id: \.day) { day in
                        VStack(spacing: 4) {
                            Capsule().fill(day.done == 0 ? Color.white.opacity(0.12) : day.day == entry.today ? .accent : .gold)
                                .frame(width: 6, height: day.done == 0 ? 6 : 10 + 30 * CGFloat(day.done) / CGFloat(top))
                                .widgetAccentable(day.done > 0)
                            Text(Day.short[Day.weekday(day.day)]).font(.system(size: 9)).foregroundStyle(Color.ink3)
                        }.frame(maxWidth: .infinity)
                    }
                }
                if r.focus > 0 {
                    Text("Focus \(r.focus) phút").font(.system(size: 11)).foregroundStyle(Color.ink2).padding(.top, 5)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        } else { Empty() }
    }
}
