import AppIntents
import WidgetKit

/// The setting behind the countdown widgets on the iPhone and the watch.
struct CountdownIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Đếm ngược"
    static let description = IntentDescription("Chọn milestone hoặc ngày nhớ để đếm ngược.")

    @Parameter(title: "Milestone")
    var event: EventEntity?

    init() {}
    init(event: EventEntity) { self.event = event }
}

struct EventEntity: AppEntity {
    let id: String
    let name: String
    let detail: String

    /// Always the nearest milestone; also what an unset widget shows.
    static let next = EventEntity(id: "next", name: "Milestone kế tiếp", detail: "Tự chuyển khi qua ngày")

    private init(id: String, name: String, detail: String) { (self.id, self.name, self.detail) = (id, name, detail) }

    init(_ event: PlannerData.Event) {
        id = event.id
        name = event.title
        detail = "\(Day.label(event.day)) · \(event.when)"
    }

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Milestone"
    static let defaultQuery = EventQuery()
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)", subtitle: "\(detail)") }
}

struct EventQuery: EntityStringQuery {
    func entities(for ids: [String]) async throws -> [EventEntity] {
        ids.compactMap { id in
            id == EventEntity.next.id ? .next : SharedStore.local()?.event(id, from: Day.key(.now)).map(EventEntity.init)
        }
    }
    func suggestedEntities() async throws -> [EventEntity] {
        [.next] + (SharedStore.local()?.choices(from: Day.key(.now)) ?? []).map(EventEntity.init)
    }
    func entities(matching text: String) async throws -> [EventEntity] {
        try await suggestedEntities().filter { $0.name.localizedStandardContains(text) }
    }
}

struct CountdownEntry: TimelineEntry {
    let date: Date
    var data: PlannerData?
    var chosen: String?
    var today: String { Day.key(date) }

    /// The chosen day, or the next milestone when none is chosen or it was deleted.
    var hero: PlannerData.Event? { chosen.flatMap { data?.event($0, from: today) } ?? data?.nextEvent(from: today) }
}

struct CountdownProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> CountdownEntry { CountdownEntry(date: .now) }

    func snapshot(for intent: CountdownIntent, in context: Context) async -> CountdownEntry {
        CountdownEntry(date: .now, data: SharedStore.local(), chosen: intent.event?.id)
    }

    func timeline(for intent: CountdownIntent, in context: Context) async -> Timeline<CountdownEntry> {
        let data = await SharedStore.latest(), now = Date.now
        let midnights = (1...3).map { Day.calendar.startOfDay(for: Day.calendar.date(byAdding: .day, value: $0, to: now)!) }
        return Timeline(entries: ([now] + midnights).map { CountdownEntry(date: $0, data: data, chosen: intent.event?.id) },
                        policy: .after(now.addingTimeInterval(30 * 60)))
    }

    #if os(watchOS)
    /// The watch face offers one ready-made countdown per day instead of a settings screen.
    func recommendations() -> [AppIntentRecommendation<CountdownIntent>] {
        [AppIntentRecommendation(intent: CountdownIntent(), description: "Milestone kế tiếp")]
            + (SharedStore.local()?.choices(from: Day.key(.now)) ?? []).prefix(14).map {
                AppIntentRecommendation(intent: CountdownIntent(event: EventEntity($0)), description: $0.title)
            }
    }
    #endif
}
