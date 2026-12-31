import SwiftUI
import WidgetKit

@main
struct PlannerWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        CountdownWidget()
        LunarWidget()
        RhythmWidget()
    }
}

struct Entry: TimelineEntry {
    let date: Date
    let data: PlannerData?
    var today: String { Day.key(date) }
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, data: nil) }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: .now, data: SharedStore.local()))
    }

    /// Asks again every half hour for edits made on the web. The midnight entries turn the day over even offline.
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        Task {
            let data = await SharedStore.latest(), now = Date.now
            let midnights = (1...3).map { Day.calendar.startOfDay(for: Day.calendar.date(byAdding: .day, value: $0, to: now)!) }
            completion(Timeline(entries: ([now] + midnights).map { Entry(date: $0, data: data) },
                                policy: .after(now.addingTimeInterval(30 * 60))))
        }
    }
}

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "today", provider: Provider()) { entry in
            TodayView(entry: entry).ground().widgetURL(URL(string: "planner://plan"))
        }
        .configurationDisplayName("Hôm nay")
        .description("Việc hôm nay, việc trễ và ngày âm.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

struct CountdownWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "countdown", intent: CountdownIntent.self, provider: CountdownProvider()) { entry in
            CountdownView(entry: entry).ground().widgetURL(URL(string: "planner://capture"))
        }
        .configurationDisplayName("Đếm ngược")
        .description("Còn bao nhiêu ngày tới milestone bạn chọn.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
    }
}

struct LunarWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "lunar", provider: Provider()) { entry in
            LunarView(entry: entry).ground().widgetURL(URL(string: "planner://plan"))
        }
        .configurationDisplayName("Âm lịch và ngày nhớ")
        .description("Ngày âm, trăng, giỗ, sinh nhật và ngày lễ sắp tới.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular, .accessoryInline])
    }
}

struct RhythmWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "rhythm", provider: Provider()) { entry in
            RhythmView(entry: entry).ground().widgetURL(URL(string: "planner://hist"))
        }
        .configurationDisplayName("Nhịp tuần")
        .description("Chuỗi ngày có việc xong và 7 ngày gần nhất.")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}
