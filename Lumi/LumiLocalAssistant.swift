import Foundation

/// The on-device, read-only companion. It is deliberately a small rule-based
/// assistant, not a pretend language model: every answer comes from the live
/// AppState or from the documented feature list. It never sends a request and
/// never writes data. DeepSeek mode remains the path for generated prose and
/// approved write actions.
enum LumiLocalAssistant {
    static func respond(
        to raw: String,
        attachmentSummary: String?,
        attachmentCount: Int = 0,
        state: AppState,
        now: Date,
        language: LumiLanguage
    ) -> String {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = text.lowercased()
        let todos = state.todos ?? []
        let pending = todos.filter { !$0.isCompleted }

        if let summary = attachmentSummary, !summary.isEmpty {
            let lead = attachmentCount > 1
                ? L10n("这些照片已在本机读了一遍：")
                : L10n("这张照片已在本机读了一遍：")
            return lead + "\n" + summary
                + "\n\n" + L10n("本地模式只做 Apple Vision 的本地识别，不上传原图，也不会假装看懂了识别不出的内容。你可以继续问我的日子、待办或专注记录。")
        }

        if containsAny(lower, ["你能做什么", "能干什么", "怎么用", "使用说明", "帮助", "help", "支持什么", "有什么功能", "这个app", "这个 app", "介绍一下拾光", "这是什么软件"]) {
            return helpText()
        }
        if containsAny(lower, ["谁开发", "谁做的", "开发者", "作者", "daniel", "关于拾光", "关于这个app", "关于这个 app"]) {
            return L10n("拾光 Lumi 由 Daniel 设计与开发。你可以在「设置 → 关于」看到署名；桌面小组件和锁屏实况框里也保留了 Lumi · Daniel。")
        }
        if containsAny(lower, ["待办", "todo", "要做", "还没做", "待完成"]) {
            return todoText(pending: pending, all: todos, now: now)
        }
        if containsAny(lower, ["专注", "focus", "计时", "timer", "番茄", "专注记录"]) {
            return focusText(state: state, now: now)
        }
        if containsAny(lower, ["照片备注", "照片的备注", "照片笔记", "photo note"]) {
            return photoNoteText(state: state)
        }
        if containsAny(lower, ["小组件", "widget", "桌面组件", "锁屏组件", "灵动岛", "实况", "实时活动"]) {
            return widgetText(state: state)
        }
        if containsAny(lower, ["怎么设置", "设置在哪里", "改外观", "改字体", "换主题", "改语言", "深色", "浅色", "强调色", "提醒", "设置"]) && !containsAny(lower, ["设置提醒给我"]) {
            return settingsText(state: state)
        }
        if containsAny(lower, ["帮我加", "添加一个", "帮我删", "删除这个", "改成", "设为", "设置成", "修改一下", "清空全部"]) {
            return L10n("本地小光是只读的，不会直接修改任何数据。你可以在对应页面亲手改；也可以在 DeepSeek 模式里让我调用工具，所有改动都会先显示一张确认卡片，点确认才会执行。")
        }
        if containsAny(lower, ["搜索", "搜一下", "找一下", "查找", "查一下"]) {
            let query = searchTerm(from: text)
            if !query.isEmpty { return searchText(query, state: state, now: now) }
        }
        if containsAny(lower, ["今天怎么样", "今日总结", "今天总结", "概览", "总结一下", "最近怎么样", "最近有什么", "今日概览", "今天有什么", "最近有什么安排", "最近有什么日子", "今天和最近", "值得期待"]) {
            return digestText(state: state, now: now)
        }
        if containsAny(lower, ["现在几点", "几点了", "今天几号", "今天星期几", "星期几", "今天的日期", "当前时间", "现在时间"]) {
            return L10nFormat("现在是 %@，%@。", LumiLogic.hmString(now), LumiLogic.cnDate(now, includeYear: true, includeWeekday: true))
        }
        if containsAny(lower, ["倒数日", "纪念日", "生日", "最近的日子", "下一个日子", "最近有什么重要的", "日子"]) {
            return eventListText(state: state, now: now)
        }

        // A plain name (no command verb) can still match a day or to-do.
        let direct = searchText(text, state: state, now: now, directOnly: true)
        if !direct.hasPrefix("__none__") { return direct }

        return L10n("本地小光看得到你此刻的拾光数据，但不会猜测没有匹配到的问题。可以这样问我：") + "\n"
            + L10n("· 今天怎么样了？") + "\n"
            + L10n("· 最近有什么日子？") + "\n"
            + L10n("· 我今天还有什么待办？") + "\n"
            + L10n("· 今天专注了多久？") + "\n"
            + L10n("· 这个 App 怎么用？") + "\n\n"
            + L10nFormat("眼下有 %lld 个日子、%lld 件待完成待办、%lld 条照片备注。", state.events.count, pending.count, (state.photoNotes ?? [:]).count)
    }

    // MARK: - Answers

    private static func helpText() -> String {
        [
            L10n("拾光 Lumi 是一本把日子、日记、照片和专注放在一起的应用。"),
            "",
            L10n("· 今天：问候、此刻时钟、主卡、待办、微光鼓励、拾句、热点、专注快捷卡、近期日子、今日纸条。"),
            L10n("· 日子：倒数日与纪念日；可编辑日期、颜色、备注，写下多条照片日记。纪念日会按起始日计算相伴天数，倒数日可设为每年重复。"),
            L10n("· 时间轴：按拍摄时间浏览系统相册的照片和视频；可以切换到日历，并为照片写只保存在拾光里的私有备注。"),
            L10n("· 小工具：待办事项、日期计算器、里程碑、倒数日相册、事件库和照片时间轴。"),
            L10n("· 专注：专注 / 短休 / 长休、轮次、自动开始下一段、提示音、本地通知和近 7 天统计；时长可用快捷按钮一次设定。"),
            L10n("· 设置：外观、强调色、字体、提示音、触感、提醒、热点、锁屏密码、Face ID、小组件与数据备份。"),
            L10n("· 小组件：那一天、日子清单、专注；还有锁屏小组件、灵动岛和专注实况框。"),
            L10n("· 小光 AI：本地模式不上传，只回答本机数据问题；DeepSeek 模式可生成文案和调用写入工具，写入前一定会有确认卡片。"),
            "",
            L10n("本地模式能帮你查看上面的全部本机数据。想让我帮你新建或修改，请切到 DeepSeek 模式或直接在页面里操作。"),
        ].joined(separator: "\n")
    }

    private static func todoText(pending: [LumiTodo], all: [LumiTodo], now: Date) -> String {
        guard !pending.isEmpty else {
            if all.isEmpty { return L10n("现在还没有待办。可以到首页的「待办事项」或「小工具 → 待办事项」添加一件小事。") }
            return L10nFormat("待办都完成了，真棒。你已经完成 %lld 件待办。", all.filter(\.isCompleted).count)
        }
        let sorted = pending.sorted { lhs, rhs in
            if lhs.priority != rhs.priority { return lhs.priority > rhs.priority }
            switch (lhs.dueDate, rhs.dueDate) {
            case let (a?, b?): return a < b
            case (_?, nil): return true
            case (nil, _?): return false
            default: return lhs.createdAt < rhs.createdAt
            }
        }
        let lines = sorted.prefix(8).enumerated().map { index, todo in
            var item = "\(index + 1). \(todo.title)"
            if let due = todo.dueDate { item += "（\(TodoDateText.dueLine(due, now: now))）" }
            if todo.priority > 0 { item += " " + L10n("· 重要") }
            return item
        }
        var reply = L10nFormat("还有 %lld 件待完成：", pending.count) + "\n" + lines.joined(separator: "\n")
        if pending.count > 8 { reply += "\n" + L10nFormat("还有 %lld 件，打开首页「待办事项」查看全部。", pending.count - 8) }
        reply += "\n" + L10n("这些只会存在本机；完成一件后告诉我「把……标记为完成」（DeepSeek 模式），或在待办页点一下圆圈。")
        return reply
    }

    private static func focusText(state: AppState, now: Date) -> String {
        let key = LumiLogic.dateKey(now)
        let today = state.stats[key] ?? DayStat()
        let timer = state.timer
        let remaining = LumiLogic.remaining(timer: timer, settings: state.settings, at: now)
        let lines: [String] = [
            L10nFormat("今天专注了 %lld 分钟，完成 %lld 轮。", today.focusSeconds / 60, today.sessions),
            timer.running
                ? L10nFormat("当前正在「%@」，还剩 %@。", timer.mode.title, LumiLogic.clockString(remaining))
                : L10nFormat("当前计时器在「%@」，没有在走。", timer.mode.title),
            L10nFormat("默认节奏：专注 %lld 分钟 · 短休 %lld 分钟 · 长休 %lld 分钟 · %lld 轮一次长休。", state.settings.focusMinutes, state.settings.shortMinutes, state.settings.longMinutes, state.settings.cycles),
            L10n("在专注页的「专注与休息」里，可以直接点 15 / 25 / 45 / 60 / 90 分钟等快捷按钮；± 仍可细调。"),
        ]
        return lines.joined(separator: "\n")
    }

    private static func photoNoteText(state: AppState) -> String {
        let notes = state.photoNotes ?? [:]
        guard !notes.isEmpty else {
            return L10n("还没有照片私有备注。进入「时间轴」，点开一张照片或视频，就可以写一条只保存在拾光里的备注。它不会写回系统相册，也不会被上传。")
        }
        let rows = notes.sorted { $0.value.updatedAt > $1.value.updatedAt }.prefix(5).map { _, note in
            "· " + String(note.text.prefix(70))
        }
        return L10nFormat("你一共有 %lld 条照片私有备注。最近的是：", notes.count) + "\n" + rows.joined(separator: "\n")
    }

    private static func widgetText(state: AppState) -> String {
        var lines = [
            L10n("添加方法：长按主屏幕或锁屏空白处 → 左上角「编辑」或「+」→ 搜索「拾光 Lumi」。"),
            L10n("· 那一天：倒数日 / 纪念日单日，可以选择样式，支持小号、中号、锁屏圆形、矩形与行内。"),
            L10n("· 日子清单：中号显示 3 个，大号显示 5 个；在 App「设置 → 选择小组件显示的日子」里先选好。"),
            L10n("· 专注：专注计时、今日次数与分钟数；也可以在专注页开启实况框和灵动岛。"),
        ]
        if LumiWidgetStore.transportReady {
            lines.append(L10n("这台手机的小组件数据通道已连通。"))
        } else {
            lines.append(L10n("当前安装没有可用的 App Group 数据通道，小组件只能显示默认占位。用免费 Apple ID 侧载时，请确认签名工具没有移除 App Group 能力。"))
        }
        return lines.joined(separator: "\n")
    }

    private static func settingsText(state: AppState) -> String {
        let settings = state.settings
        return [
            L10nFormat("当前：%@ · %@ · %@，专注 %lld 分钟，语言 %@。", settings.appearance.title, (settings.fontChoice ?? .system).title, (settings.chimeStyle ?? .soft).title, settings.focusMinutes, (settings.language ?? .zhHans).title),
            L10n("在「今天」右上角的齿轮打开设置。那里可以调外观、强调色、字体、语言、触感、完成提示音、提醒、热点、锁屏密码、小组件与备份。"),
            L10n("锁屏密码、Face ID 和 DeepSeek API Key 不会交给 AI 读取或修改，需要你手动在设置里管理。"),
        ].joined(separator: "\n")
    }

    private static func digestText(state: AppState, now: Date) -> String {
        let key = LumiLogic.dateKey(now)
        let stat = state.stats[key] ?? DayStat()
        let pending = (state.todos ?? []).filter { !$0.isCompleted }
        let upcoming = state.events
            .filter { LumiLogic.moment(for: $0, at: now).state != .passed }
            .sorted { LumiLogic.moment(for: $0, at: now).sortDate < LumiLogic.moment(for: $1, at: now).sortDate }
        var lines = [
            L10nFormat("%@，今天是 %@。", LumiLogic.greeting(now), LumiLogic.cnDate(now, includeYear: true, includeWeekday: true)),
        ]
        if let next = upcoming.first {
            lines.append(L10nFormat("最近的日子是「%@」：%@。", next.title, momentLine(for: next, now: now)))
        } else {
            lines.append(L10n("还没有安排在日历前面的日子。"))
        }
        lines.append(pending.isEmpty ? L10n("待办已经全部完成。") : L10nFormat("还有 %lld 件待办，最靠前的是「%@」。", pending.count, pending.sorted { lhs, rhs in
            (lhs.dueDate ?? .distantFuture) < (rhs.dueDate ?? .distantFuture)
        }.first?.title ?? ""))
        lines.append(L10nFormat("今天专注了 %lld 分钟，%lld 轮。", stat.focusSeconds / 60, stat.sessions))
        if let note = state.stickyNote, !note.isEmpty { lines.append(L10nFormat("今日纸条写着：%@", note)) }
        return lines.joined(separator: "\n")
    }

    private static func eventListText(state: AppState, now: Date) -> String {
        guard !state.events.isEmpty else {
            return L10n("还没有日子。到「日子」页点右上角加号，或者在「小工具 → 事件库」挑一个主题开始。")
        }
        let sorted = state.events.sorted { lhs, rhs in
            let a = LumiLogic.moment(for: lhs, at: now)
            let b = LumiLogic.moment(for: rhs, at: now)
            if (a.state == .passed) != (b.state == .passed) { return a.state != .passed }
            if a.state == .passed { return a.sortDate > b.sortDate }
            return a.sortDate < b.sortDate
        }
        let rows = sorted.prefix(8).map { "· \($0.title) — \(momentLine(for: $0, now: now))" }
        var reply = L10nFormat("一共有 %lld 个日子。最近的几个是：", state.events.count) + "\n" + rows.joined(separator: "\n")
        if sorted.count > 8 { reply += "\n" + L10nFormat("还有 %lld 个，在「日子」里都能看到。", sorted.count - 8) }
        return reply
    }

    private static func momentLine(for event: DayEvent, now: Date) -> String {
        let moment = LumiLogic.moment(for: event, at: now)
        switch moment.state {
        case .countdown:
            return L10nFormat("还有 %lld 天 · %@", moment.days, LumiLogic.cnDate(moment.targetDate, includeYear: true))
        case .passed:
            return L10nFormat("已经过去 %lld 天", moment.elapsedDays)
        case .anniversaryToday:
            return L10n("今天就是纪念日")
        case .anniversary:
            return L10nFormat("已经相伴 %lld 天 · 距离下一次纪念日 %lld 天", moment.elapsedDays, moment.days)
        case .anniversaryNotStarted:
            return L10nFormat("还有 %lld 天开始", moment.days)
        }
    }

    /// A direct name lookup. Returns a sentinel when nothing matched.
    private static func searchText(_ raw: String, state: AppState, now: Date, directOnly: Bool = false) -> String {
        let query = queryStripped(raw)
        guard !query.isEmpty else { return directOnly ? "__none__" : L10n("想找什么呢？请告诉我要搜索的词。") }
        var lines: [String] = []
        for event in state.events where matches(event.title + " " + event.note + " " + (event.entries ?? []).map(\.text).joined(separator: " "), query) {
            lines.append("· \(L10n("日子"))：\(event.title) — \(momentLine(for: event, now: now))")
        }
        for todo in (state.todos ?? []) where matches(todo.title + " " + todo.note, query) {
            lines.append("· \(L10n("待办"))：\(todo.title)\(todo.isCompleted ? "（" + L10n("已完成") + "）" : "")")
        }
        for (_, note) in (state.photoNotes ?? [:]) where matches(note.text, query) {
            lines.append("· \(L10n("照片备注"))：\(String(note.text.prefix(60)))")
        }
        if lines.isEmpty { return directOnly ? "__none__" : L10nFormat("没有找到和「%@」有关的日子、待办或照片备注。", query) }
        return L10nFormat("找到 %lld 条和「%@」有关的内容：", lines.count, query) + "\n" + lines.prefix(10).joined(separator: "\n")
    }

    // MARK: - Helpers

    private static func containsAny(_ text: String, _ needles: [String]) -> Bool {
        needles.contains { text.contains($0) }
    }

    private static func matches(_ haystack: String, _ needle: String) -> Bool {
        haystack.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    private static func queryStripped(_ raw: String) -> String {
        var value = raw
        for token in ["帮我搜索", "搜索一下", "搜一下", "找一下", "查找", "搜索", "查一下", "找", "查", "「", "」", "\"", "“", "”"] {
            value = value.replacingOccurrences(of: token, with: "")
        }
        return value.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
    }

    private static func searchTerm(from raw: String) -> String {
        queryStripped(raw)
    }
}
