import ActivityKit
import SwiftUI
import WidgetKit

// MARK: - Widget bundle

@main
struct LumiWidgetsBundle: WidgetBundle {
    var body: some Widget {
        LumiFocusLiveActivity()
        LumiCountdownSlotWidget(slot: 2)
        LumiCountdownSlotWidget(slot: 3)
        LumiCountdownSlotWidget(slot: 4)
        LumiCountdownSlotWidget(slot: 5)
        LumiCountdownWidget()
        LumiDaysWidget()
        LumiFocusWidget()
    }
}

// MARK: - Shared presentation helpers

struct LumiWidgetStrings {
    let language: String

    static var deviceLanguageCode: String {
        let preferred = Locale.preferredLanguages.first?.lowercased() ?? ""
        if preferred.hasPrefix("zh") {
            if preferred.contains("hant") || preferred.contains("-tw") || preferred.contains("-hk") || preferred.contains("-mo") {
                return "zh-Hant"
            }
            return "zh-Hans"
        }
        return "en"
    }

    func pick(_ hans: String, _ hant: String, _ en: String) -> String {
        if language.lowercased().hasPrefix("en") { return en }
        if language.lowercased().contains("hant") { return hant }
        return hans
    }

    var today: String { pick("就是今天", "就是今天", "Today") }
    var dayUnit: String { pick("天", "天", "days") }
    var remainingLead: String { pick("还有", "還有", "to go") }
    var passedLead: String { pick("已过", "已過", "ago") }
    var elapsedLead: String { pick("已经", "已經", "since") }
    var alreadyLead: String { pick("已经", "已經", "already") }
    var backToLumiCycle: String { pick("回到拾光继续这一轮", "回到拾光繼續這一輪", "Open Lumi to continue") }
    var pauseShort: String { pick("暂停", "暫停", "Paused") }
    var focusLabel: String { pick("专注", "專注", "Focus") }
    var shortLabel: String { pick("短休", "短休", "Short break") }
    var longLabel: String { pick("长休", "長休", "Long break") }
    var noEvents: String { pick("先拾光里记下一个日子", "先拾光裡記下一個日子", "Add a day in Lumi first") }
    var focus: String { pick("专注", "專注", "Focus") }
    var rest: String { pick("休息", "休息", "Break") }
    var running: String { pick("专注中", "專注中", "Focusing") }
    var paused: String { pick("已暂停", "已暫停", "Paused") }
    var backToLumi: String { pick("回到拾光继续", "回到拾光繼續", "Open Lumi to continue") }
    var todayFocus: String { pick("今日专注", "今日專注", "Today") }
    var sessions: String { pick("次", "次", "sessions") }
    var minutes: String { pick("分钟", "分鐘", "min") }
    var noTimer: String { pick("把注意力，交还给此刻。", "把注意力，交還給此刻。", "Give this moment your attention.") }
    var startFocus: String { pick("准备好，就开始", "準備好，就開始", "Ready when you are") }
    var focusSessions: String { pick("次专注", "次專注", "sessions") }
    var focusMinutes: String { pick("分钟专注", "分鐘專注", "minutes") }
    var daysTogether: String { pick("相伴的日子", "相伴的日子", "days together") }
    var upcoming: String { pick("接下来的日子", "接下來的日子", "Coming up") }
    var changeDay: String { pick("换日子", "換日子", "Change day") }

    func modeName(for token: String?, fallback: String) -> String {
        switch token {
        case "focus": return focusLabel
        case "short": return shortLabel
        case "long": return longLabel
        default: return fallback
        }
    }

    func cycleLabel(mode: String?, done: Int?, cycles: Int?, fallback: String) -> String {
        if mode == "focus", let done, let cycles {
            return pick("\(done) / \(cycles) 轮", "\(done) / \(cycles) 輪", "\(done) / \(cycles) rounds")
        }
        if mode == "short" || mode == "long" {
            return pick("歇一会儿", "歇一會兒", "Take a breather")
        }
        return fallback
    }
}

extension LumiWidgetEvent {
    /// Resolve the next occurrence of an annual countdown at the timeline's
    /// date. Calendar days are the source of truth: an annual date stays
    /// "today" for the whole day, even after its stored time has passed.
    func effectiveTarget(at date: Date) -> Date {
        guard annual == true else { return targetDate }
        let calendar = Calendar.current
        let month = calendar.component(.month, from: targetDate)
        let day = calendar.component(.day, from: targetDate)
        let hour = calendar.component(.hour, from: targetDate)
        let minute = calendar.component(.minute, from: targetDate)
        let startYear = calendar.component(.year, from: date)
        let today = calendar.startOfDay(for: date)
        for year in startYear...(startYear + 2) {
            let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)) ?? targetDate
            let range = calendar.range(of: .day, in: .month, for: first)?.count ?? day
            if let candidate = calendar.date(from: DateComponents(
                year: year, month: month, day: min(day, range), hour: hour, minute: minute
            )), calendar.startOfDay(for: candidate) >= today {
                return candidate
            }
        }
        return targetDate
    }

    func days(from date: Date) -> Int {
        let calendar = Calendar.current
        let from = calendar.startOfDay(for: date)
        let to = calendar.startOfDay(for: effectiveTarget(at: date))
        return calendar.dateComponents([.day], from: from, to: to).day ?? 0
    }

    /// Completed calendar days since the original saved date. A first-day
    /// anniversary is 0, matching the elapsed-day count shown in the app.
    func elapsedDays(at date: Date) -> Int? {
        guard isAnniversary, let startDate else { return nil }
        let calendar = Calendar.current
        let from = calendar.startOfDay(for: startDate)
        let to = calendar.startOfDay(for: date)
        return calendar.dateComponents([.day], from: from, to: to).day
    }

    /// Calendar days until the next yearly anniversary, with today as 0.
    func daysToNextAnniversary(at date: Date) -> Int? {
        guard isAnniversary, let startDate else { return nil }
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: date)
        let month = calendar.component(.month, from: startDate)
        let day = calendar.component(.day, from: startDate)
        let startYear = calendar.component(.year, from: today)
        for year in startYear...(startYear + 2) {
            let first = calendar.date(from: DateComponents(year: year, month: month, day: 1)) ?? startDate
            let range = calendar.range(of: .day, in: .month, for: first)?.count ?? day
            if let candidate = calendar.date(from: DateComponents(year: year, month: month, day: min(day, range))) {
                let target = calendar.startOfDay(for: candidate)
                if target >= today {
                    return calendar.dateComponents([.day], from: today, to: target).day
                }
            }
        }
        return nil
    }

    var tint: Color {
        Color(lumiHex: colorHex) ?? Color(red: 0.86, green: 0.39, blue: 0.51)
    }

    func dateLine(_ strings: LumiWidgetStrings, at date: Date? = nil) -> String {
        let calendar = Calendar.current
        let resolved = date.map { effectiveTarget(at: $0) } ?? targetDate
        let month = calendar.component(.month, from: resolved)
        let day = calendar.component(.day, from: resolved)
        let year = calendar.component(.year, from: resolved)
        if strings.language.lowercased().hasPrefix("en") {
            return "\(month)/\(day)/\(year)"
        }
        return "\(year)年\(month)月\(day)日"
    }

    func statusLine(at date: Date, strings: LumiWidgetStrings) -> String {
        let value = days(from: date)
        if isAnniversary, let elapsed = elapsedDays(at: date) {
            if elapsed < 0 {
                return strings.pick("还有 \(abs(value)) 天开始", "還有 \(abs(value)) 天開始", "starts in \(abs(value)) days")
            }
            if elapsed == 0 { return strings.pick("从今天开始记录", "從今天開始記錄", "day 1") }
            return strings.pick("已经走过 \(elapsed) 天", "已經走過 \(elapsed) 天", "\(elapsed) days together")
        }
        if value == 0 { return strings.today }
        if isAnniversary {
            return strings.pick("相伴 \(abs(value)) 天", "相伴 \(abs(value)) 天", "\(abs(value)) days together")
        }
        if value > 0 {
            return strings.pick("还有 \(value) 天", "還有 \(value) 天", "\(value) days to go")
        }
        return strings.pick("已过 \(-value) 天", "已過 \(-value) 天", "\(-value) days ago")
    }
}

extension Color {
    init?(lumiHex: String) {
        var value = lumiHex.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        guard value.count == 6, let number = Int(value, radix: 16) else { return nil }
        self.init(
            red: Double((number >> 16) & 0xFF) / 255,
            green: Double((number >> 8) & 0xFF) / 255,
            blue: Double(number & 0xFF) / 255
        )
    }
}

private func nextRefresh(_ now: Date, extraSeconds: TimeInterval = 0) -> Date {
    let midnight = Calendar.current.nextDate(
        after: now,
        matching: DateComponents(hour: 0, minute: 1),
        matchingPolicy: .nextTime
    ) ?? now.addingTimeInterval(3600)
    if extraSeconds > 0 {
        return min(midnight, now.addingTimeInterval(extraSeconds))
    }
    return midnight
}

private func secondsClock(_ seconds: Int) -> String {
    let value = max(0, seconds)
    return String(format: "%02d:%02d", value / 60, value % 60)
}

private func brandFooter(_ strings: LumiWidgetStrings, showsChangeDay: Bool = false) -> some View {
    HStack(spacing: 4) {
        Image(systemName: "sparkles")
            .font(.system(size: 9, weight: .semibold))
        Text("Lumi")
            .font(.system(size: 10, weight: .bold, design: .rounded))
        Spacer(minLength: 0)
        if showsChangeDay {
            Text(strings.changeDay)
                .font(.system(size: 9.5, weight: .bold, design: .rounded))
        } else {
            Text("Daniel")
                .font(.system(size: 9, weight: .medium, design: .rounded))
                .opacity(0.72)
        }
    }
    .foregroundStyle(.secondary)
}

private func widgetBackdrop(_ accent: Color) -> some View {
    ZStack {
        LinearGradient(
            colors: [
                Color(red: 0.995, green: 0.965, blue: 0.97),
                Color(red: 0.955, green: 0.92, blue: 0.95),
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        Circle()
            .fill(accent.opacity(0.16))
            .frame(width: 150, height: 150)
            .blur(radius: 22)
            .offset(x: 62, y: -58)
        Circle()
            .fill(Color.white.opacity(0.6))
            .frame(width: 100, height: 100)
            .blur(radius: 26)
            .offset(x: -72, y: 72)
    }
}

// MARK: - Live Activity / Dynamic Island

struct LumiFocusLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LumiActivityAttributes.self) { context in
            let strings = LumiWidgetStrings(language: context.state.language ?? LumiWidgetStrings.deviceLanguageCode)
            let modeTitle = strings.modeName(for: context.state.mode, fallback: context.state.modeTitle)
            let cycleText = strings.cycleLabel(mode: context.state.mode, done: context.state.cycleDone, cycles: context.state.cycles, fallback: context.state.cycleText)
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.18), lineWidth: 4)
                    Circle()
                        .trim(from: 0, to: max(0.02, min(1, context.state.progress)))
                        .stroke(
                            Color(red: 0.92, green: 0.45, blue: 0.57),
                            style: StrokeStyle(lineWidth: 4, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                    Image(systemName: context.state.paused ? "pause.fill" : "hourglass")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 42, height: 42)
                VStack(alignment: .leading, spacing: 3) {
                    Text(context.attributes.appName)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.65))
                    Text(context.state.paused ? "\(strings.paused) · \(modeTitle)" : modeTitle)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                    if context.state.paused {
                        Text(strings.backToLumiCycle)
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.7))
                    } else {
                        Text(timerInterval: Date()...context.state.endsAt, countsDown: true)
                            .font(.system(size: 25, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                    }
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(cycleText)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.65))
                    Text("Lumi · Daniel")
                        .font(.system(size: 9, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.42))
                }
            }
            .padding(16)
            .activityBackgroundTint(Color(red: 0.10, green: 0.085, blue: 0.12))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let strings = LumiWidgetStrings(language: context.state.language ?? LumiWidgetStrings.deviceLanguageCode)
            let modeTitle = strings.modeName(for: context.state.mode, fallback: context.state.modeTitle)
            let cycleText = strings.cycleLabel(mode: context.state.mode, done: context.state.cycleDone, cycles: context.state.cycles, fallback: context.state.cycleText)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: context.state.paused ? "pause.fill" : "hourglass")
                        .foregroundStyle(Color(red: 0.95, green: 0.52, blue: 0.65))
                        .font(.system(size: 16, weight: .semibold))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(cycleText)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.paused ? strings.paused : modeTitle)
                        .font(.system(size: 13, weight: .bold))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if context.state.paused {
                        Text(strings.backToLumiCycle)
                            .font(.system(size: 12, weight: .medium))
                    } else {
                        Text(timerInterval: Date()...context.state.endsAt, countsDown: true)
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    }
                }
            } compactLeading: {
                Image(systemName: context.state.paused ? "pause.fill" : "hourglass")
                    .foregroundStyle(Color(red: 0.95, green: 0.52, blue: 0.65))
            } compactTrailing: {
                if context.state.paused {
                    Text(strings.pauseShort).font(.system(size: 10, weight: .semibold))
                } else {
                    Text(timerInterval: Date()...context.state.endsAt, countsDown: true)
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .frame(width: 48)
                }
            } minimal: {
                Image(systemName: context.state.paused ? "pause.fill" : "hourglass")
                    .foregroundStyle(Color(red: 0.95, green: 0.52, blue: 0.65))
            }
        }
    }
}

// MARK: - Configurable single-day widget

struct LumiCountdownEntry: TimelineEntry {
    let date: Date
    let snapshot: LumiWidgetSnapshot
    let event: LumiWidgetEvent
    let layout: LumiCountdownLayout
    let strings: LumiWidgetStrings
    /// Fixed-date widgets are per-instance and do not read a DayEvent.
    let isFixedDate: Bool
    let displayMode: LumiFixedDateDisplay
}

struct LumiCountdownProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> LumiCountdownEntry {
        let snapshot = LumiWidgetStore.load()
        return LumiCountdownEntry(
            date: Date(),
            snapshot: snapshot,
            event: snapshot.primaryEvent,
            layout: .classic,
            strings: LumiWidgetStrings(language: snapshot.language ?? LumiWidgetStrings.deviceLanguageCode),
            isFixedDate: false,
            displayMode: .automatic
        )
    }

    func snapshot(for configuration: LumiCountdownConfiguration, in context: Context) async -> LumiCountdownEntry {
        makeEntry(configuration: configuration)
    }

    func timeline(for configuration: LumiCountdownConfiguration, in context: Context) async -> Timeline<LumiCountdownEntry> {
        let entry = makeEntry(configuration: configuration)
        return Timeline(entries: [entry], policy: .after(nextRefresh(entry.date)))
    }

    func makeEntry(configuration: LumiCountdownConfiguration) -> LumiCountdownEntry {
        let now = Date()
        let snapshot = LumiWidgetStore.load()
        let strings = LumiWidgetStrings(language: snapshot.language ?? LumiWidgetStrings.deviceLanguageCode)
        let source = configuration.dateSource
        if source == .fixed, let fixedDate = configuration.fixedDate {
            let calendar = Calendar.current
            let day = calendar.startOfDay(for: fixedDate)
            let cleanedTitle = String((configuration.customTitle ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .prefix(30))
            let title = cleanedTitle.isEmpty ? fixedDateTitle(day, strings: strings) : cleanedTitle
            let fixedEvent = LumiWidgetEvent(
                id: "fixed-date",
                title: title,
                targetDate: day,
                kind: "countdown",
                colorHex: snapshot.accentHex,
                note: "",
                startDate: day,
                annual: configuration.annual
            )
            return LumiCountdownEntry(
                date: now,
                snapshot: snapshot,
                event: fixedEvent,
                layout: configuration.layout ?? .classic,
                strings: strings,
                isFixedDate: true,
                displayMode: configuration.fixedDisplay ?? .automatic
            )
        }
        let event: LumiWidgetEvent
        if source == .automatic {
            event = snapshot.primaryEvent
        } else if let identifier = configuration.event?.id,
           let selected = snapshot.allEvents.first(where: { $0.id == identifier }) {
            event = selected
        } else {
            event = snapshot.primaryEvent
        }
        return LumiCountdownEntry(
            date: now,
            snapshot: snapshot,
            event: event,
            layout: configuration.layout ?? .classic,
            strings: strings,
            isFixedDate: false,
            displayMode: .automatic
        )
    }

    private func fixedDateTitle(_ date: Date, strings: LumiWidgetStrings) -> String {
        let calendar = Calendar.current
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        let year = calendar.component(.year, from: date)
        if strings.language.lowercased().hasPrefix("en") {
            return "\(month)/\(day)/\(year)"
        }
        return "\(year)年\(month)月\(day)日"
    }

    /// Static slot widgets can't receive an AppIntent. Read the day chosen for
    /// that slot from the app snapshot, falling back to the normal primary day.
    func makeSlotEntry(eventID: String?) -> LumiCountdownEntry {
        let now = Date()
        let snapshot = LumiWidgetStore.load()
        let strings = LumiWidgetStrings(language: snapshot.language ?? LumiWidgetStrings.deviceLanguageCode)
        let event = eventID.flatMap { id in
            snapshot.allEvents.first(where: { $0.id == id })
        } ?? snapshot.primaryEvent
        return LumiCountdownEntry(
            date: now,
            snapshot: snapshot,
            event: event,
            layout: .classic,
            strings: strings,
            isFixedDate: false,
            displayMode: .automatic
        )
    }
}

struct LumiCountdownWidgetView: View {
    let entry: LumiCountdownEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var hostColorScheme

    private var days: Int { entry.event.days(from: entry.date) }
    private var anniversaryDays: Int? {
        guard let elapsed = entry.event.elapsedDays(at: entry.date) else { return nil }
        return elapsed >= 0 ? elapsed : nil
    }
    private var anniversaryStartsToday: Bool {
        entry.event.isAnniversary && entry.event.elapsedDays(at: entry.date) == 0
    }
    private var countdownToday: Bool { !entry.event.isAnniversary && days == 0 }
    private var showsToday: Bool { countdownToday || anniversaryStartsToday }
    private var mainNumber: Int { anniversaryDays ?? abs(days) }
    private var leadText: String {
        if entry.event.isAnniversary {
            // A future anniversary start is still waiting; only a started
            // anniversary should say "already".
            return anniversaryDays == nil
                ? entry.strings.pick("还有", "還有", "in")
                : entry.strings.elapsedLead
        }
        if entry.isFixedDate, entry.displayMode == .since, days < 0 { return entry.strings.elapsedLead }
        if days > 0 { return entry.strings.pick("距离", "距離", "in") }
        if days < 0 { return entry.strings.pick("已过", "已過", "since") }
        return ""
    }
    private var shortLead: String {
        if entry.event.isAnniversary {
            return anniversaryDays == nil ? entry.strings.remainingLead : entry.strings.dayUnit
        }
        if days > 0 { return entry.strings.remainingLead }
        if days < 0 {
            return entry.isFixedDate && entry.displayMode == .since ? entry.strings.elapsedLead : entry.strings.passedLead
        }
        return ""
    }
    private var accent: Color { entry.event.tint }
    private var isAccessory: Bool {
        family == .accessoryCircular || family == .accessoryRectangular || family == .accessoryInline
    }

    @ViewBuilder private var mainContent: some View {
        switch family {
        case .accessoryInline:
            Text("\(entry.event.title) · \(entry.event.statusLine(at: entry.date, strings: entry.strings))")
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    if showsToday {
                        Image(systemName: "sparkles")
                            .font(.system(size: 17, weight: .bold))
                        Text(entry.strings.today)
                            .font(.system(size: 8, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    } else {
                        Text("\(mainNumber)")
                            .font(.system(size: 25, weight: .bold, design: .rounded))
                            .minimumScaleFactor(0.65)
                            .lineLimit(1)
                        Text(shortLead)
                            .font(.system(size: 8, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.65)
                    }
                }
                .padding(2)
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text("Lumi · Daniel")
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                Text(entry.event.title)
                    .font(.system(size: 13, weight: .bold))
                    .lineLimit(1)
                Text(entry.event.statusLine(at: entry.date, strings: entry.strings))
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
            }
        default:
            homeContent
        }
    }

    @ViewBuilder private var homeContent: some View {
        if family == .systemSmall {
            VStack(alignment: .leading, spacing: 3) {
                if entry.layout != .minimal {
                    brandFooter(entry.strings, showsChangeDay: true)
                } else {
                    Spacer(minLength: 0)
                }
                Spacer(minLength: 2)
                Image(systemName: entry.event.isAnniversary ? "heart.fill" : "hourglass")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
                Text(entry.event.title)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .lineLimit(2)
                    .minimumScaleFactor(0.74)
                if showsToday {
                    Text(entry.strings.today)
                        .font(.system(size: 25, weight: .bold, design: .rounded))
                        .foregroundStyle(accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                } else {
                    if !leadText.isEmpty, entry.layout != .minimal {
                        Text(leadText)
                            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("\(mainNumber)")
                            .font(.system(size: 36, weight: .bold, design: .rounded))
                            .foregroundStyle(accent)
                            .minimumScaleFactor(0.65)
                            .lineLimit(1)
                        Text(entry.strings.dayUnit)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                }
                if entry.layout == .note, !entry.event.note.isEmpty {
                    Text(entry.event.note)
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(.primary.opacity(0.78))
                        .lineLimit(2)
                        .minimumScaleFactor(0.78)
                } else {
                    Text(entry.layout == .minimal ? entry.event.dateLine(entry.strings, at: entry.date) : (showsToday ? entry.event.dateLine(entry.strings, at: entry.date) : statusDetail))
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
        } else {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    brandFooter(entry.strings, showsChangeDay: true)
                    Spacer(minLength: 2)
                    if showsToday {
                        Text(entry.strings.today)
                            .font(.system(size: 29, weight: .bold, design: .rounded))
                            .foregroundStyle(accent)
                            .minimumScaleFactor(0.65)
                            .lineLimit(1)
                    } else {
                        if !leadText.isEmpty {
                            Text(leadText)
                                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text("\(mainNumber)")
                                .font(.system(size: 44, weight: .bold, design: .rounded))
                                .foregroundStyle(accent)
                                .minimumScaleFactor(0.65)
                                .lineLimit(1)
                            Text(entry.strings.dayUnit)
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                    }
                    Text(statusDetail)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Rectangle()
                    .fill(accent.opacity(0.22))
                    .frame(width: 1)

                VStack(alignment: .leading, spacing: 5) {
                    Image(systemName: entry.event.isAnniversary ? "heart.fill" : "hourglass")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(accent)
                    Text(entry.event.title)
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .lineLimit(2)
                        .minimumScaleFactor(0.78)
                    Text(entry.event.isAnniversary ? entry.strings.pick("纪念日", "紀念日", "Anniversary") : entry.strings.pick("倒数日", "倒數日", "Countdown"))
                        .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(accent)
                        .lineLimit(1)
                    Text(entry.event.dateLine(entry.strings, at: entry.date))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if entry.layout == .note, !entry.event.note.isEmpty {
                        Text(entry.event.note)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.primary.opacity(0.72))
                            .lineLimit(2)
                    } else if entry.layout != .minimal {
                        Text(entry.event.isAnniversary ? entry.strings.daysTogether : entry.strings.remainingLead)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var statusDetail: String {
        if showsToday { return entry.event.dateLine(entry.strings, at: entry.date) }
        if let anniversaryDays {
            if days == 0 { return entry.strings.pick("从今天开始记录", "從今天開始記錄", "day 1") }
            let next = max(0, entry.event.daysToNextAnniversary(at: entry.date) ?? 0)
            if next == 0 { return entry.strings.pick("已经走过 \(anniversaryDays) 天 · 今天就是周年纪念日", "已經走過 \(anniversaryDays) 天 · 今天就是週年紀念日", "\(anniversaryDays) days together · anniversary today") }
            return entry.strings.pick("已经走过 \(anniversaryDays) 天 · 距下次 \(next) 天", "已經走過 \(anniversaryDays) 天 · 距下次 \(next) 天", "\(anniversaryDays) days together · \(next) to next")
        }
        if days > 0 { return entry.strings.pick("距离那一天还有 \(days) 天", "距離那一天還有 \(days) 天", "\(days) days to go") }
        return entry.strings.pick("已经好好走过 \(abs(days)) 天", "已經好好走過 \(abs(days)) 天", "\(abs(days)) days since")
    }

    var body: some View {
        mainContent
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .environment(\.colorScheme, isAccessory ? hostColorScheme : .light)
            .containerBackground(for: .widget) {
                if isAccessory {
                    Color.clear
                } else {
                    widgetBackdrop(accent)
                }
            }
    }
}

/// Same timeline and views as the configurable provider, but driven by a
/// StaticConfiguration. Some enterprise re-signers leave WG AppIntent
/// resolution unable to find the widget's intent ("No AppIntent in
/// snapshot(for:with:)"), which leaves every widget on the springboard as a
/// system skeleton. Static configuration never resolves an AppIntent, so it
/// keeps the widgets working while still using the app's default primary day.
struct LumiCountdownStaticProvider: TimelineProvider {
    private func entry() -> LumiCountdownEntry {
        LumiCountdownProvider().makeEntry(configuration: LumiCountdownConfiguration())
    }

    func placeholder(in context: Context) -> LumiCountdownEntry { entry() }

    func getSnapshot(in context: Context, completion: @escaping (LumiCountdownEntry) -> Void) {
        completion(entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LumiCountdownEntry>) -> Void) {
        let entry = entry()
        completion(Timeline(entries: [entry], policy: .after(nextRefresh(entry.date))))
    }
}

struct LumiCountdownWidget: Widget {
    let kind: String = "LumiCountdownWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LumiCountdownStaticProvider()) { entry in
            LumiCountdownWidgetView(entry: entry)
                .widgetURL(LumiDeepLink.widgetPickerURL)
        }
        .configurationDisplayName("拾光 · 那一天")
        .description("把选定的日子放在桌面，自动更新倒数或纪念日。轻点组件右上角「换日子」即可选择。设计与开发：Daniel。")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

/// Signature-independent fallback for multiple single-day widgets: each slot
/// is its own static kind, so WidgetKit never needs to resolve an AppIntent.
/// The day is chosen in App → 小组件 → 多块「那一天」.
struct LumiCountdownSlotProvider: TimelineProvider {
    let slot: Int

    private func entry() -> LumiCountdownEntry {
        let snapshot = LumiWidgetStore.load()
        return LumiCountdownProvider().makeSlotEntry(eventID: snapshot.slotEventIDs?[String(slot)])
    }

    func placeholder(in context: Context) -> LumiCountdownEntry { entry() }

    func getSnapshot(in context: Context, completion: @escaping (LumiCountdownEntry) -> Void) {
        completion(entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LumiCountdownEntry>) -> Void) {
        let entry = entry()
        completion(Timeline(entries: [entry], policy: .after(nextRefresh(entry.date))))
    }
}

struct LumiCountdownSlotWidget: Widget {
    let slot: Int
    init() { self.slot = 2 }
    init(slot: Int) { self.slot = slot }
    var kind: String { "LumiCountdownWidgetSlot\(slot)" }

    private var displayName: LocalizedStringKey {
        switch slot {
        case 2: return "拾光 · 那一天 · 第 2 块"
        case 3: return "拾光 · 那一天 · 第 3 块"
        case 4: return "拾光 · 那一天 · 第 4 块"
        default: return "拾光 · 那一天 · 第 5 块"
        }
    }

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LumiCountdownSlotProvider(slot: slot)) { entry in
            LumiCountdownWidgetView(entry: entry)
                .widgetURL(LumiDeepLink.widgetPickerURL)
        }
        .configurationDisplayName(displayName)
        .description("多块「那一天」的固定槽位：在 App「小组件选日 → 多块『那一天』」里为第 2–5 块各选一个日子。不需要长按编辑，任何签名都能显示。设计与开发：Daniel。")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

/// Fresh-kind AppIntent configuration for per-widget day selection. The
/// original static widgets stay registered so already-placed instances keep
/// rendering; this new descriptor is the one that exposes WidgetKit's
/// system editor (long press → Edit Widget) for every individual instance.
struct LumiCountdownEditableWidget: Widget {
    let kind: String = "LumiCountdownWidgetEditable"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: LumiCountdownConfiguration.self, provider: LumiCountdownProvider()) { entry in
            LumiCountdownWidgetView(entry: entry)
                .widgetURL(LumiDeepLink.widgetPickerURL)
        }
        .configurationDisplayName("拾光 · 那一天（可编辑）")
        .description("为这一块单独选日子、日期来源和样式。长按组件 →「编辑小组件」即可更改，每一块都不同。设计与开发：Daniel。")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

// MARK: - Upcoming days list widget

struct LumiDaysEntry: TimelineEntry {
    let date: Date
    let snapshot: LumiWidgetSnapshot
    let events: [LumiWidgetEvent]
    let strings: LumiWidgetStrings
}

struct LumiDaysProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> LumiDaysEntry {
        let snapshot = LumiWidgetStore.load()
        return LumiDaysEntry(
            date: Date(),
            snapshot: snapshot,
            events: Array(snapshot.preferredEvents.prefix(4)),
            strings: LumiWidgetStrings(language: snapshot.language ?? LumiWidgetStrings.deviceLanguageCode)
        )
    }

    func snapshot(for configuration: LumiDaysConfiguration, in context: Context) async -> LumiDaysEntry {
        makeEntry(configuration: configuration)
    }

    func timeline(for configuration: LumiDaysConfiguration, in context: Context) async -> Timeline<LumiDaysEntry> {
        let entry = makeEntry(configuration: configuration)
        return Timeline(entries: [entry], policy: .after(nextRefresh(entry.date)))
    }

    func makeEntry(configuration: LumiDaysConfiguration) -> LumiDaysEntry {
        let now = Date()
        let snapshot = LumiWidgetStore.load()
        let all = snapshot.allEvents
        let preferred = snapshot.preferredEvents
        func resolve(_ entity: LumiWidgetEntity?) -> LumiWidgetEvent? {
            guard let entity, !entity.isBlank else { return nil }
            return all.first(where: { $0.id == entity.id })
        }

        // Day 1 is the required slot. If its saved id no longer exists, fall
        // back to the app's primary/preferred day instead of rendering empty.
        var events: [LumiWidgetEvent] = []
        if let primary = resolve(configuration.day1) ?? preferred.first ?? all.first {
            events.append(primary)
        }
        let primaryID = events.first?.id
        let remainingPreferred = preferred.filter { $0.id != primaryID }
        for (index, entity) in [configuration.day2, configuration.day3, configuration.day4, configuration.day5].enumerated() {
            if let entity {
                // The explicit "不显示" option hides this slot.
                if entity.isBlank { continue }
                guard let event = resolve(entity), !events.contains(where: { $0.id == event.id }) else { continue }
                events.append(event)
            } else if index < remainingPreferred.count {
                // Not touched yet: keep the app-level default day for this
                // position. Choosing "不显示" stores .blank, which skips it.
                let fallback = remainingPreferred[index]
                if !events.contains(where: { $0.id == fallback.id }) { events.append(fallback) }
            }
        }
        if events.isEmpty { events = preferred }
        return LumiDaysEntry(
            date: now,
            snapshot: snapshot,
            events: events,
            strings: LumiWidgetStrings(language: snapshot.language ?? LumiWidgetStrings.deviceLanguageCode)
        )
    }
}

struct LumiDaysStaticProvider: TimelineProvider {
    private func entry() -> LumiDaysEntry {
        LumiDaysProvider().makeEntry(configuration: LumiDaysConfiguration())
    }

    func placeholder(in context: Context) -> LumiDaysEntry { entry() }

    func getSnapshot(in context: Context, completion: @escaping (LumiDaysEntry) -> Void) {
        completion(entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LumiDaysEntry>) -> Void) {
        let entry = entry()
        completion(Timeline(entries: [entry], policy: .after(nextRefresh(entry.date))))
    }
}

struct LumiDaysWidgetView: View {
    let entry: LumiDaysEntry
    @Environment(\.widgetFamily) private var family

    private var visibleCount: Int { family == .systemLarge ? 5 : (family == .systemMedium ? 3 : 1) }
    private var backdropColor: Color {
        if family == .systemSmall, let first = entry.events.first { return first.tint }
        return Color(red: 0.86, green: 0.39, blue: 0.51)
    }

    var body: some View {
        Group {
            if family == .systemSmall {
                smallContent
            } else if entry.events.count == 1, let event = entry.events.first {
                singleDayHero(event)
            } else {
                regularContent
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .environment(\.colorScheme, .light)
        .containerBackground(for: .widget) {
            widgetBackdrop(backdropColor)
        }
    }

    /// Compact 2×2 "Days Matter"-style hero. The first chosen/nearest day
    /// gets the large numeral; the full multi-day list remains on medium/large.
    @ViewBuilder private var smallContent: some View {
        if let event = entry.events.first {
            let elapsed = event.elapsedDays(at: entry.date)
            let diff = event.days(from: entry.date)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(event.title)
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    Spacer(minLength: 2)
                    Text(entry.strings.changeDay)
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(event.tint)
                }
                Spacer(minLength: 2)
                if diff == 0 && (elapsed == nil || elapsed == 0) {
                    Text(entry.strings.today)
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(event.tint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                } else {
                    Text(elapsed != nil ? (elapsed! >= 0 ? entry.strings.elapsedLead : entry.strings.remainingLead) : (diff > 0 ? entry.strings.remainingLead : entry.strings.passedLead))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(elapsed.map { abs($0) } ?? abs(diff))")
                            .font(.system(size: 54, weight: .bold, design: .rounded))
                            .foregroundStyle(event.tint)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.62)
                        Text(entry.strings.dayUnit)
                            .font(.system(size: 12, weight: .bold, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 2)
                Text(event.dateLine(entry.strings, at: entry.date))
                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(2)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: "calendar.badge.plus")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(entry.strings.noEvents)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Medium/Large with only the required first day used to be a single tiny
    /// list row followed by empty space. Use the day as a proper focal point
    /// and let the numeral scale with the widget's height instead.
    private func singleDayHero(_ event: LumiWidgetEvent) -> some View {
        GeometryReader { proxy in
            let isLarge = family == .systemLarge
            let height = max(proxy.size.height, 1)
            let numberSize: CGFloat = isLarge
                ? min(100, max(76, height * 0.42))
                : min(62, max(46, height * 0.46))
            let titleSize: CGFloat = isLarge ? 20 : 14
            let leadSize: CGFloat = isLarge ? 15 : 11.5
            let unitSize: CGFloat = isLarge ? 18 : 12
            let dateSize: CGFloat = isLarge ? 12.5 : 10
            let elapsed = event.elapsedDays(at: entry.date)
            let diff = event.days(from: entry.date)
            let today = diff == 0 && (elapsed == nil || elapsed == 0)
            let lead = elapsed != nil
                ? (elapsed! >= 0 ? entry.strings.elapsedLead : entry.strings.remainingLead)
                : (diff > 0 ? entry.strings.remainingLead : entry.strings.passedLead)
            let number = elapsed.map { abs($0) } ?? abs(diff)
            VStack(alignment: .leading, spacing: isLarge ? 6 : 3) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(event.title)
                        .font(.system(size: titleSize, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.68)
                    Spacer(minLength: 2)
                    Text(entry.strings.changeDay)
                        .font(.system(size: isLarge ? 10 : 9, weight: .bold, design: .rounded))
                        .foregroundStyle(event.tint)
                }
                Spacer(minLength: 0)
                if today {
                    Text(entry.strings.today)
                        .font(.system(size: numberSize * 0.62, weight: .bold, design: .rounded))
                        .foregroundStyle(event.tint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                } else {
                    Text(lead)
                        .font(.system(size: leadSize, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: isLarge ? 7 : 4) {
                        Text("\(number)")
                            .font(.system(size: numberSize, weight: .bold, design: .rounded))
                            .foregroundStyle(event.tint)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.62)
                        Text(entry.strings.dayUnit)
                            .font(.system(size: unitSize, weight: .bold, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(event.dateLine(entry.strings, at: entry.date))
                        .font(.system(size: dateSize, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    if isLarge {
                        Spacer(minLength: 4)
                        Text(event.statusLine(at: entry.date, strings: entry.strings))
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(event.tint)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                if isLarge, let note = entry.snapshot.stickyNote, !note.isEmpty {
                    Text(note)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .padding(.top, 2)
                }
            }
            .padding(.vertical, 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }

    private var regularContent: some View {
        let isLarge = family == .systemLarge
        let titleSize: CGFloat = isLarge ? 15 : 13
        let dateSize: CGFloat = isLarge ? 10.5 : 9.5
        let statusSize: CGFloat = isLarge ? 12.5 : 11
        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 5) {
                Image(systemName: "sparkles")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(red: 0.86, green: 0.39, blue: 0.51))
                Text(entry.strings.upcoming)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                Spacer(minLength: 0)
                Text("Lumi · \(entry.strings.changeDay)")
                    .font(.system(size: 9, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            if entry.events.isEmpty {
                Spacer()
                HStack(spacing: 7) {
                    Image(systemName: "calendar.badge.plus")
                    Text(entry.strings.noEvents)
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(.secondary)
                Spacer()
            } else {
                ForEach(Array(entry.events.prefix(visibleCount))) { event in
                    HStack(spacing: 9) {
                        Circle()
                            .fill(event.tint)
                            .frame(width: 7, height: 7)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(event.title)
                                .font(.system(size: titleSize, weight: .semibold, design: .rounded))
                                .lineLimit(1)
                            Text(event.dateLine(entry.strings, at: entry.date))
                                .font(.system(size: dateSize, weight: .medium))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Text(event.statusLine(at: entry.date, strings: entry.strings))
                            .font(.system(size: statusSize, weight: .bold, design: .rounded))
                            .foregroundStyle(event.tint)
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                    }
                    if event.id != entry.events.prefix(visibleCount).last?.id {
                        Divider().opacity(0.45)
                    }
                }
                if family == .systemLarge {
                    Spacer(minLength: 0)
                    if let note = entry.snapshot.stickyNote, !note.isEmpty {
                        Text(note)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
            }
        }
    }
}

struct LumiDaysWidget: Widget {
    let kind: String = "LumiDaysWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LumiDaysStaticProvider()) { entry in
            LumiDaysWidgetView(entry: entry)
                .widgetURL(LumiDeepLink.widgetPickerURL)
        }
        .configurationDisplayName("拾光 · 日子清单")
        .description("显示 App 内「日子清单」选中的日子：小号大数字，中号和大号显示多个日子。轻点组件右上角「换日子」即可选择。设计与开发：Daniel。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

/// Per-widget editable list. Keeps its own kind so existing Static instances
/// remain valid while the system editor can be offered for new instances.
struct LumiDaysEditableWidget: Widget {
    let kind: String = "LumiDaysWidgetEditable"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: LumiDaysConfiguration.self, provider: LumiDaysProvider()) { entry in
            LumiDaysWidgetView(entry: entry)
                .widgetURL(LumiDeepLink.widgetPickerURL)
        }
        .configurationDisplayName("拾光 · 日子清单（可编辑）")
        .description("为这一块单独选最多五个日子，长按组件 →「编辑小组件」即可更改；每一块都不同。设计与开发：Daniel。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - Focus timer & stats widget

struct LumiFocusEntry: TimelineEntry {
    let date: Date
    let snapshot: LumiWidgetSnapshot
    let focus: LumiWidgetFocusState
    let showStats: Bool
    let strings: LumiWidgetStrings
}

struct LumiFocusProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> LumiFocusEntry {
        let snapshot = LumiWidgetStore.load()
        return LumiFocusEntry(
            date: Date(),
            snapshot: snapshot,
            focus: snapshot.focus ?? .idle,
            showStats: true,
            strings: LumiWidgetStrings(language: snapshot.language ?? LumiWidgetStrings.deviceLanguageCode)
        )
    }

    func snapshot(for configuration: LumiFocusConfiguration, in context: Context) async -> LumiFocusEntry {
        makeEntry(configuration: configuration)
    }

    func timeline(for configuration: LumiFocusConfiguration, in context: Context) async -> Timeline<LumiFocusEntry> {
        let entry = makeEntry(configuration: configuration)
        if entry.focus.running, let endsAt = entry.focus.endsAt, endsAt > entry.date {
            let expiredAt = endsAt.addingTimeInterval(1)
            let expiredFocus = LumiWidgetFocusState(
                running: false,
                modeTitle: entry.focus.modeTitle,
                endsAt: nil,
                remainingSeconds: 0,
                todaySessions: entry.focus.todaySessions,
                todayFocusMinutes: entry.focus.todayFocusMinutes,
                paused: false
            )
            let expired = LumiFocusEntry(
                date: expiredAt,
                snapshot: entry.snapshot,
                focus: expiredFocus,
                showStats: entry.showStats,
                strings: entry.strings
            )
            return Timeline(entries: [entry, expired], policy: .after(nextRefresh(expiredAt, extraSeconds: 300)))
        }
        return Timeline(entries: [entry], policy: .after(nextRefresh(entry.date, extraSeconds: 300)))
    }

    func makeEntry(configuration: LumiFocusConfiguration) -> LumiFocusEntry {
        let now = Date()
        let snapshot = LumiWidgetStore.load()
        return LumiFocusEntry(
            date: now,
            snapshot: snapshot,
            focus: snapshot.focus ?? .idle,
            showStats: configuration.showStats,
            strings: LumiWidgetStrings(language: snapshot.language ?? LumiWidgetStrings.deviceLanguageCode)
        )
    }
}

struct LumiFocusStaticProvider: TimelineProvider {
    private func entry() -> LumiFocusEntry {
        LumiFocusProvider().makeEntry(configuration: LumiFocusConfiguration())
    }

    func placeholder(in context: Context) -> LumiFocusEntry { entry() }

    func getSnapshot(in context: Context, completion: @escaping (LumiFocusEntry) -> Void) {
        completion(entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LumiFocusEntry>) -> Void) {
        let entry = entry()
        completion(Timeline(entries: [entry], policy: .after(nextRefresh(entry.date))))
    }
}

struct LumiFocusWidgetView: View {
    let entry: LumiFocusEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var hostColorScheme

    private var focusColor: Color { Color(red: 0.87, green: 0.39, blue: 0.52) }
    private var isAccessory: Bool {
        family == .accessoryCircular || family == .accessoryRectangular || family == .accessoryInline
    }

    private var runningNow: Bool {
        entry.focus.running && (entry.focus.endsAt ?? .distantPast) > entry.date
    }
    private var pausedNow: Bool {
        !runningNow && entry.focus.paused == true && entry.focus.remainingSeconds > 0
    }

    private var timerText: Text {
        if runningNow, let endsAt = entry.focus.endsAt {
            return Text(timerInterval: entry.date...endsAt, countsDown: true)
        } else {
            return Text(secondsClock(entry.focus.remainingSeconds))
        }
    }

    @ViewBuilder private var content: some View {
        switch family {
        case .accessoryInline:
            if runningNow {
                Text("Lumi · \(entry.focus.modeTitle) ") + timerText
            } else if pausedNow {
                Text("Lumi · \(entry.strings.paused) ") + timerText
            } else {
                Text("Lumi · \(entry.strings.todayFocus) \(entry.focus.todayFocusMinutes) min")
            }
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: runningNow ? "timer" : (pausedNow ? "pause.fill" : "sparkles"))
                        .font(.system(size: 15, weight: .bold))
                    if runningNow || pausedNow {
                        timerText
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .multilineTextAlignment(.center)
                    } else {
                        Text("\(entry.focus.todayFocusMinutes)")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                        Text(entry.strings.minutes)
                            .font(.system(size: 8, weight: .semibold))
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .padding(2)
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text("Lumi · Daniel")
                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                Text(runningNow ? entry.strings.running : (pausedNow ? entry.strings.paused : entry.focus.modeTitle))
                    .font(.system(size: 12, weight: .bold))
                if runningNow || pausedNow {
                    timerText
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        .monospacedDigit()
                } else {
                    Text("\(entry.strings.todayFocus) \(entry.focus.todayFocusMinutes) \(entry.strings.minutes) · \(entry.focus.todaySessions) \(entry.strings.sessions)")
                        .font(.system(size: 10, weight: .semibold))
                        .lineLimit(2)
                }
            }
        default:
            homeContent
        }
    }

    @ViewBuilder private var homeContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            brandFooter(entry.strings)
            Spacer(minLength: 2)
            HStack(spacing: 6) {
                Image(systemName: runningNow ? "timer" : (pausedNow ? "pause.fill" : "sparkles"))
                    .font(.system(size: 12, weight: .semibold))
                Text(runningNow ? entry.strings.running : (pausedNow ? entry.strings.paused : entry.strings.focus))
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(focusColor)

            if runningNow {
                timerText
                    .font(.system(size: family == .systemSmall ? 31 : 36, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .minimumScaleFactor(0.62)
                    .lineLimit(1)
                Text(entry.strings.backToLumi)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else if pausedNow {
                timerText
                    .font(.system(size: 27, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                Text(entry.strings.backToLumi)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else {
                Text(entry.focus.modeTitle)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .lineLimit(1)
                Text(entry.strings.noTimer)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
            }

            if entry.showStats {
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(entry.focus.todayFocusMinutes)")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundStyle(focusColor)
                        Text(entry.strings.minutes)
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("\(entry.focus.todaySessions)")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundStyle(focusColor)
                        Text(entry.strings.sessions)
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .environment(\.colorScheme, isAccessory ? hostColorScheme : .light)
            .containerBackground(for: .widget) {
                if isAccessory {
                    Color.clear
                } else {
                    widgetBackdrop(focusColor)
                }
            }
    }
}

struct LumiFocusWidget: Widget {
    let kind: String = "LumiFocusWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LumiFocusStaticProvider()) { entry in
            LumiFocusWidgetView(entry: entry)
        }
        .configurationDisplayName("拾光 · 专注")
        .description("在桌面或锁屏看见正在进行的专注、暂停状态与今日积累。设计与开发：Daniel。")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}
