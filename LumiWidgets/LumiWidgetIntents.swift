import AppIntents
import Foundation

// MARK: - Configurable day entity

struct LumiWidgetEntity: AppEntity, Identifiable, Hashable {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "日子")
    static var defaultQuery = LumiWidgetEntityQuery()

    let id: String
    let title: String

    var displayRepresentation: DisplayRepresentation {
        if id == Self.blankID {
            return DisplayRepresentation(title: "不显示")
        }
        return DisplayRepresentation(title: "\(title)")
    }

    static let blankID = "__lumi_blank__"
    static let blank = LumiWidgetEntity(id: blankID, title: "不显示")
    var isBlank: Bool { id == Self.blankID }

    init(id: String, title: String) {
        self.id = id
        self.title = title
    }

    init(event: LumiWidgetEvent) {
        id = event.id
        title = event.title
    }
}

struct LumiWidgetEntityQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [LumiWidgetEntity] {
        let events = LumiWidgetStore.load().allEvents
        return identifiers.compactMap { identifier in
            events.first(where: { $0.id == identifier }).map(LumiWidgetEntity.init(event:))
        }
    }

    func suggestedEntities() async throws -> [LumiWidgetEntity] {
        LumiWidgetStore.load().allEvents.map(LumiWidgetEntity.init(event:))
    }

    func defaultResult() async -> LumiWidgetEntity? {
        LumiWidgetStore.load().allEvents.first.map(LumiWidgetEntity.init(event:))
    }
}

/// Picker for the optional 2nd–5th days. Returning the explicit "不显示"
/// entity gives the system widget editor a real row the person can select to
/// leave a slot empty. A missing value remains "use the app's default list",
/// so existing widgets keep their previous default behavior.
struct LumiDaysEmptyOptionQuery: EntityQuery {
    private func options() -> [LumiWidgetEntity] {
        [LumiWidgetEntity.blank] + LumiWidgetStore.load().allEvents.map(LumiWidgetEntity.init(event:))
    }

    func entities(for identifiers: [String]) async throws -> [LumiWidgetEntity] {
        let all = options()
        return identifiers.compactMap { identifier in
            all.first(where: { $0.id == identifier })
        }
    }

    func suggestedEntities() async throws -> [LumiWidgetEntity] {
        options()
    }

    func defaultResult() async -> LumiWidgetEntity? {
        nil
    }
}

enum LumiCountdownLayout: String, AppEnum {
    case classic
    case note
    case minimal

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "组件样式")
    static var caseDisplayRepresentations: [LumiCountdownLayout: DisplayRepresentation] = [
        .classic: DisplayRepresentation(title: "经典倒数"),
        .note: DisplayRepresentation(title: "心情便笺"),
        .minimal: DisplayRepresentation(title: "极简数字"),
    ]
}

/// Where "That Day" gets its date from. `automatic` and `saved` keep the
/// existing App Group snapshot flow; `fixed` stores a local calendar day on
/// this widget instance only, so it works even when the day library is empty.
enum LumiDateSource: String, AppEnum {
    case automatic
    case saved
    case fixed

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "日期来源")
    static var caseDisplayRepresentations: [LumiDateSource: DisplayRepresentation] = [
        .automatic: DisplayRepresentation(title: "自动 · 主卡日子"),
        .saved: DisplayRepresentation(title: "已保存的日子"),
        .fixed: DisplayRepresentation(title: "固定日期 · 直接选日历日"),
    ]
}

enum LumiFixedDateDisplay: String, AppEnum {
    case automatic
    case countdown
    case since

    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "显示口径")
    static var caseDisplayRepresentations: [LumiFixedDateDisplay: DisplayRepresentation] = [
        .automatic: DisplayRepresentation(title: "自动 · 前倒数后正数"),
        .countdown: DisplayRepresentation(title: "倒数"),
        .since: DisplayRepresentation(title: "正数已过"),
    ]
}

struct LumiCountdownConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "拾光 · 那一天"
    static var description = IntentDescription("选择已保存的日子，或直接挑任意一个固定日期，不必先在日子库里建记录。由 Daniel 设计开发。")

    @Parameter(title: "显示的日子")
    var event: LumiWidgetEntity?

    @Parameter(title: "日期来源")
    var dateSource: LumiDateSource?

    @Parameter(title: "固定日期（直接选日历日）")
    var fixedDate: Date?

    @Parameter(title: "固定日期名称（可选，最多 30 字）")
    var customTitle: String?

    @Parameter(title: "固定日期每年重复", default: false)
    var annual: Bool

    @Parameter(title: "固定日期显示口径")
    var fixedDisplay: LumiFixedDateDisplay?

    @Parameter(title: "展示样式")
    var layout: LumiCountdownLayout?

    init() {}
}

struct LumiDaysConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "拾光 · 日子清单"
    static var description = IntentDescription("第 1 个日子必选，第 2–5 个日子可选「不显示」；每一块组件分别保存。只选一个日子时，中号和大号会自动放大成焦点排版。由 Daniel 设计开发。")

    // Five ordinary entity pickers are more reliable than an optional array in
    // the system widget editor: an optional [AppEntity] can render as an empty
    // collection with no way to add items. Every widget instance stores its
    // own five choices, so several "日子清单" widgets are independent.
    @Parameter(title: "第 1 个日子（必选）")
    var day1: LumiWidgetEntity?

    @Parameter(title: "第 2 个日子", query: LumiDaysEmptyOptionQuery())
    var day2: LumiWidgetEntity?

    @Parameter(title: "第 3 个日子", query: LumiDaysEmptyOptionQuery())
    var day3: LumiWidgetEntity?

    @Parameter(title: "第 4 个日子", query: LumiDaysEmptyOptionQuery())
    var day4: LumiWidgetEntity?

    @Parameter(title: "第 5 个日子", query: LumiDaysEmptyOptionQuery())
    var day5: LumiWidgetEntity?

    var pickedEvents: [LumiWidgetEntity] {
        [day1, day2, day3, day4, day5].compactMap { $0 }.filter { !$0.isBlank }
    }

    init() {}
}

struct LumiFocusConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "拾光 · 专注"
    static var description = IntentDescription("在桌面与锁屏查看专注计时和今天的小小积累。由 Daniel 设计开发。")

    @Parameter(title: "显示今日统计", default: true)
    var showStats: Bool

    init() {}
}
