import AppIntents
import Foundation

// MARK: - Configurable day entity

struct LumiWidgetEntity: AppEntity, Identifiable, Hashable {
    static var typeDisplayRepresentation = TypeDisplayRepresentation(name: "日子")
    static var defaultQuery = LumiWidgetEntityQuery()

    let id: String
    let title: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)")
    }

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

struct LumiCountdownConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "拾光 · 那一天"
    static var description = IntentDescription("选择想在桌面或锁屏上看见的日子，以及它的展示样式。由 Daniel 设计开发。")

    @Parameter(title: "显示的日子")
    var event: LumiWidgetEntity?

    @Parameter(title: "展示样式")
    var layout: LumiCountdownLayout?

    init() {}
}

struct LumiDaysConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "拾光 · 日子清单"
    static var description = IntentDescription("挑选想一起放在组件里的纪念日与倒数日；不选时自动显示最近的几个日子。由 Daniel 设计开发。")

    @Parameter(title: "一起显示的日子")
    var events: [LumiWidgetEntity]?

    init() {}
}

struct LumiFocusConfiguration: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "拾光 · 专注"
    static var description = IntentDescription("在桌面与锁屏查看专注计时和今天的小小积累。由 Daniel 设计开发。")

    @Parameter(title: "显示今日统计", default: true)
    var showStats: Bool

    init() {}
}
