import SwiftUI
import WidgetKit

@main
struct PlannerWatchWidgets: WidgetBundle {
    var body: some Widget {
        FocusWidget()
        FocusStartWidget()
        AddWidget()
        DayWidget()
        CountdownWidget()
    }
}

struct Entry: TimelineEntry {
    let date: Date
    var data: PlannerData?
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: .now, data: SharedStore.local()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        Task {
            let data = await SharedStore.latest(), now = Date.now
            let midnight = Day.calendar.startOfDay(for: Day.calendar.date(byAdding: .day, value: 1, to: now)!)
            completion(Timeline(entries: [Entry(date: now, data: data), Entry(date: midnight, data: data)],
                                policy: .after(now.addingTimeInterval(30 * 60))))
        }
    }
}

/// One tap from the watch face to dictating a task.
struct AddWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "add", provider: Provider()) { _ in
            AddWidgetView().containerBackground(.clear, for: .widget).widgetURL(URL(string: "planner://add"))
        }
        .configurationDisplayName("Đọc để thêm việc")
        .description("Bấm rồi nói, việc vào thẳng Planner.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}

struct AddWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var body: some View {
        switch family {
        case .accessoryInline: Label("Thêm việc", systemImage: "mic.fill")
        case .accessoryCorner:
            CornerIcon(name: "mic.fill").widgetLabel("Thêm việc")
        case .accessoryRectangular:
            HStack(spacing: 10) {
                Image(systemName: "mic.circle.fill").font(.system(size: 38)).foregroundStyle(Color.accent).widgetAccentable()
                VStack(alignment: .leading) {
                    Text("Thêm việc").font(.headline)
                    Text("Bấm rồi nói").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        default:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "mic.fill").font(.title2).foregroundStyle(Color.accent).widgetAccentable()
            }
        }
    }
}

struct DayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "day", provider: Provider()) { entry in
            DayWidgetView(entry: entry).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Hôm nay")
        .description("Việc còn lại trong ngày.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}

struct DayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: Entry

    var body: some View {
        let today = Day.key(entry.date), open = entry.data?.open(on: today) ?? []
        let total = entry.data?.total(on: today) ?? 0, late = entry.data?.overdue(before: today).count ?? 0
        let progress = total > 0 ? Double(total - open.count) / Double(total) : 0
        switch family {
        case .accessoryInline: Text(open.isEmpty ? "Xong việc hôm nay" : "\(open.count) việc hôm nay")
        case .accessoryCorner:
            Text("\(open.count)").font(.system(size: 24, weight: .medium)).widgetCurvesContent().widgetLabel { Gauge(value: progress) { Text("việc") }.tint(Color.accent) }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.data == nil ? "Mở Planner một lần" : open.isEmpty ? "Hôm nay hết việc" : "\(open.count) việc hôm nay")
                    .font(.headline).foregroundStyle(Color.accent).widgetAccentable()
                ForEach(open.prefix(2)) { Text($0.title).lineLimit(1).privacySensitive() }
                if open.count < 2, late > 0 { Text("\(late) việc trễ").foregroundStyle(Color.rose) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            Gauge(value: progress) { Text("việc") } currentValueLabel: { Text("\(open.count)") }
                .gaugeStyle(.accessoryCircular).tint(Color.accent)
        }
    }
}

struct CountdownWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "countdown", intent: CountdownIntent.self, provider: CountdownProvider()) { entry in
            CountdownWidgetView(entry: entry).containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Đếm ngược")
        .description("Còn bao nhiêu ngày tới milestone bạn chọn.")
        .supportedFamilies([.accessoryRectangular, .accessoryCircular, .accessoryCorner, .accessoryInline])
    }
}

struct CountdownWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: CountdownEntry

    var body: some View {
        if let hero = entry.hero {
            let number = hero.days == 0 ? "Nay" : "\(abs(hero.days))"
            switch family {
            case .accessoryInline: Text("\(hero.title) · \(hero.when)")
            case .accessoryCorner:
                Text(number).font(.system(size: 24, weight: .medium)).widgetCurvesContent().foregroundStyle(Color.accent).widgetAccentable()
                    .widgetLabel(hero.title)
            case .accessoryRectangular:
                HStack(spacing: 10) {
                    Text(number).font(.system(size: 40, weight: .medium)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                        .foregroundStyle(Color.accent).widgetAccentable()
                    VStack(alignment: .leading, spacing: 0) {
                        Text(hero.title).font(.headline).lineLimit(2).minimumScaleFactor(0.8).privacySensitive()
                        Text(hero.days == 0 ? "hôm nay" : (hero.days < 0 ? "ngày đã qua · " : "ngày nữa · ") + Day.label(hero.day))
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 0)
                }
            default:
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: -2) {
                        Text(number).font(.system(size: 22, weight: .medium)).minimumScaleFactor(0.6)
                            .foregroundStyle(Color.accent).widgetAccentable()
                        Text(hero.days < 0 ? "đã qua" : "ngày").font(.system(size: 10))
                    }
                }
            }
        } else {
            Text(entry.data == nil ? "Mở Planner một lần" : "Chưa có milestone")
        }
    }
}
