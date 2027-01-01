import SwiftUI
import WidgetKit

struct FocusEntry: TimelineEntry {
    let date: Date
    var timer = FocusTimer()
}

struct FocusProvider: TimelineProvider {
    func placeholder(in context: Context) -> FocusEntry { FocusEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (FocusEntry) -> Void) {
        completion(FocusEntry(date: .now, timer: .current))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<FocusEntry>) -> Void) {
        // Logs a session that ended while the app was closed.
        let ended = FocusTimer.settle() != nil
        let timer = FocusTimer.current
        var entries = [FocusEntry(date: .now, timer: timer)]
        if let end = timer.end {
            var after = timer
            after.reset()
            entries.append(FocusEntry(date: end, timer: after))
        }
        let timeline = Timeline(entries: entries, policy: timer.end.map { .after($0.addingTimeInterval(1)) } ?? .never)
        guard ended else { return completion(timeline) }
        Task { await TaskInbox.send(); completion(timeline) }
    }
}

/// The time left on the watch face. Opens the countdown.
struct FocusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "focus", provider: FocusProvider()) { entry in
            FocusWidgetView(timer: entry.timer).containerBackground(.clear, for: .widget).widgetURL(URL(string: "planner://focus"))
        }
        .configurationDisplayName("Tập trung")
        .description("Thời gian còn lại của phiên tập trung.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}

/// A button: one tap starts the session.
struct FocusStartWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "focusStart", provider: FocusProvider()) { _ in
            FocusStartView().containerBackground(.clear, for: .widget).widgetURL(URL(string: "planner://focus/start"))
        }
        .configurationDisplayName("Bắt đầu tập trung")
        .description("Bấm một lần là đếm ngược ngay.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner])
    }
}

struct FocusStartView: View {
    @Environment(\.widgetFamily) private var family
    var body: some View {
        if family == .accessoryCorner {
            CornerIcon(name: "play.fill").widgetLabel("Tập trung")
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "play.fill").font(.title2).foregroundStyle(Color.accent).widgetAccentable()
            }
        }
    }
}

/// An icon filling the round spot in a corner.
struct CornerIcon: View {
    let name: String
    var body: some View {
        ZStack {
            AccessoryWidgetBackground()
            Image(systemName: name).resizable().scaledToFit().padding(9).foregroundStyle(Color.accent).widgetAccentable()
        }
    }
}

struct FocusWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let timer: FocusTimer

    private var span: ClosedRange<Date>? { timer.end.map { $0.addingTimeInterval(-timer.total)...$0 } }
    private var still: String { timer.idle ? "\(timer.minutes)′" : FocusTimer.clock(timer.left ?? 0) }
    private var part: Double { timer.idle ? 1 : timer.remaining(at: .now) / timer.total }

    var body: some View {
        switch family {
        case .accessoryInline:
            if let span { Text("Tập trung ") + Text(timerInterval: span, countsDown: true) }
            else { Label(timer.idle ? "Tập trung" : "Tạm dừng \(still)", systemImage: "timer") }
        case .accessoryCorner:
            time.font(.system(size: 24, weight: .medium)).widgetCurvesContent()
                .foregroundStyle(Color.accent).widgetAccentable()
                .widgetLabel {
                    if let span { ProgressView(timerInterval: span, countsDown: true) { } currentValueLabel: { }.tint(Color.accent) }
                    else { Text(timer.idle ? "Tập trung" : "Tạm dừng") }
                }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Text(timer.title ?? "Tập trung").font(.caption).foregroundStyle(.secondary).lineLimit(1).privacySensitive(timer.title != nil)
                time.font(.system(size: 32, weight: .light)).foregroundStyle(Color.accent).widgetAccentable()
                if let span { ProgressView(timerInterval: span, countsDown: true) { } currentValueLabel: { }.tint(Color.accent) }
                else { ProgressView(value: part).tint(Color.accent).opacity(timer.idle ? 0.4 : 1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            if let span {
                ProgressView(timerInterval: span, countsDown: true) { } currentValueLabel: {
                    time.font(.system(size: 13, weight: .medium)).minimumScaleFactor(0.6)
                }
                .progressViewStyle(.circular).tint(Color.accent).widgetAccentable()
            } else {
                Gauge(value: part) { } currentValueLabel: {
                    Text(still).font(.system(size: timer.idle ? 18 : 13, weight: .medium)).minimumScaleFactor(0.6)
                }
                .gaugeStyle(.accessoryCircularCapacity).tint(Color.accent).widgetAccentable()
            }
        }
    }

    @ViewBuilder private var time: some View {
        if let span { Text(timerInterval: span, countsDown: true).monospacedDigit().lineLimit(1) }
        else { Text(still).monospacedDigit().lineLimit(1) }
    }
}
