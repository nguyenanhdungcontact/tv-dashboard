import AppIntents
import WidgetKit

struct AddTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Thêm việc"
    static let description = IntentDescription("Thêm một việc mới vào Planner mà không cần mở app.")

    @Parameter(title: "Việc", requestValueDialog: "Bạn cần làm gì?")
    var task: String

    @Parameter(title: "Ngày", default: .someday)
    var day: TaskDay

    @Parameter(title: "Dự án")
    var project: ProjectEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Thêm \(\.$task) vào \(\.$day)") { \.$project }
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        let title = task.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { throw $task.needsValueError("Bạn cần làm gì?") }
        let sent = await TaskInbox.add(title: title, day: day.key, project: project?.id)
        WidgetCenter.shared.reloadAllTimelines()
        return .result(dialog: sent ? "Đã thêm: \(title)" : "Đã lưu trên máy: \(title). Việc sẽ vào Planner khi có mạng.")
    }
}

enum TaskDay: String, AppEnum {
    case someday, today, tomorrow

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Ngày"
    static let caseDisplayRepresentations: [TaskDay: DisplayRepresentation] = [
        .someday: "Chưa xếp ngày", .today: "Hôm nay", .tomorrow: "Ngày mai"]

    var key: String? {
        let today = Day.key(.now)
        return switch self { case .someday: nil; case .today: today; case .tomorrow: Day.add(today, 1) }
    }
}

struct ProjectEntity: AppEntity {
    let id: String
    let name: String

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Dự án"
    static let defaultQuery = ProjectQuery()
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct ProjectQuery: EntityQuery {
    private var all: [ProjectEntity] { (SharedStore.local()?.projects ?? []).map { ProjectEntity(id: $0.id, name: $0.name) } }
    func entities(for ids: [String]) async throws -> [ProjectEntity] { all.filter { ids.contains($0.id) } }
    func suggestedEntities() async throws -> [ProjectEntity] { all }
}

/// Makes "Thêm việc" show up by itself in Shortcuts, Siri, Spotlight and the Action button settings.
struct PlannerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddTaskIntent(), phrases: ["Thêm việc vào \(.applicationName)", "Add a task to \(.applicationName)"],
                    shortTitle: "Thêm việc", systemImageName: "plus.circle")
    }
}
