import SwiftUI
import PhotosUI
import UIKit

enum EventEditorRoute: Identifiable {
    case create(EventKind)
    case edit(DayEvent)

    var id: String {
        switch self {
        case .create(let kind): return "create-\(kind.rawValue)"
        case .edit(let event): return "edit-\(event.id.uuidString)"
        }
    }
}

struct EventCategoryChips: View {
    let events: [DayEvent]
    @Binding var selection: LumiEventCategory?

    private var categories: [LumiEventCategory] {
        LumiEventCategory.allCases.filter { category in
            events.contains { $0.resolvedCategory == category }
        }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(title: "全部", symbol: "square.grid.2x2.fill", count: events.count, category: nil)
                ForEach(categories) { category in
                    chip(
                        title: category.title,
                        symbol: category.symbol,
                        count: events.filter { $0.resolvedCategory == category }.count,
                        category: category
                    )
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func chip(title: String, symbol: String, count: Int, category: LumiEventCategory?) -> some View {
        let selected = selection == category
        return Button {
            withAnimation(.easeOut(duration: 0.16)) { selection = category }
            LumiFeedback.selection()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(LumiTheme.font(size: 10.5, weight: .semibold))
                Text((category == nil ? L10n("全部") : title) + " \(count)").font(LumiTheme.font(size: 12, weight: .semibold))
            }
            .foregroundStyle(selected ? Color.white : LumiTheme.secondaryLabel)
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background(Capsule().fill(selected ? LumiTheme.accentSolid : LumiTheme.raised.opacity(0.8)))
        }
        .buttonStyle(LumiPressStyle(scale: 0.94))
        .accessibilityLabel(L10nFormat("分类：%@，%lld 个日子%@", title, count, selected ? L10n("，已选中") : ""))
    }
}

/// The former Countdowns and Anniversaries tabs are merged here so the bottom
/// bar can give a dedicated slot to the system Photos timeline.
struct DaysView: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var segmentAnimation

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(LumiDaysSegment.allCases) { segment in
                    let selected = store.daysSegment == segment
                    Button {
                        if reduceMotion {
                            store.setDaysSegment(segment)
                        } else {
                            withAnimation(.spring(response: 0.34, dampingFraction: 0.84)) {
                                store.setDaysSegment(segment)
                            }
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: segment.symbol)
                                .font(LumiTheme.font(size: 13, weight: .semibold))
                            Text(segment.title)
                        }
                        .font(LumiTheme.font(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(selected ? Color.primary : LumiTheme.secondaryLabel)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background {
                            if selected {
                                Capsule()
                                    .fill(LumiTheme.card)
                                    .shadow(color: Color.black.opacity(0.09), radius: 6, x: 0, y: 2)
                                    .matchedGeometryEffect(id: "days-segment-pill", in: segmentAnimation)
                            }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(4)
            .background(Capsule().fill(LumiTheme.raised.opacity(0.82)))
            .overlay(Capsule().strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
            .padding(.horizontal, 20)
            .padding(.top, 6)
            .padding(.bottom, 2)

            Group {
                switch store.daysSegment {
                case .countdowns:
                    CountdownsView()
                case .anniversaries:
                    AnniversariesView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct CountdownsView: View {
    @EnvironmentObject private var store: LumiStore
    @State private var editorRoute: EventEditorRoute?
    @State private var pendingDelete: DayEvent?
    @State private var categoryFilter: LumiEventCategory?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                planHeader(.countdown)
                if !allEvents.isEmpty { EventCategoryChips(events: allEvents, selection: $categoryFilter) }
                if sorted.isEmpty {
                    EmptyStateView(
                        symbol: "hourglass",
                        title: "还没有正在期待的日子",
                        message: "一场旅行、一次见面，或一个小小的目标，都可以从记下它的那一刻开始。"
                    ) {
                        Button {
                            editorRoute = .create(.countdown)
                        } label: {
                            Label("记下第一个倒数日", systemImage: "plus")
                        }
                        .buttonStyle(LumiPrimaryButtonStyle())
                    }
                } else {
                    LazyVStack(spacing: 14) {
                        ForEach(sorted) { event in
                            EventCardView(
                                event: event,
                                onEdit: { editorRoute = .edit(event) },
                                onDelete: { pendingDelete = event }
                            )
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
        .padding(.bottom, LumiLayout.tabContentBottomClearance)
        }
        .lumiScrollMemory("days.countdowns")
        .lumiScrollClock()
        .sheet(item: $editorRoute) { route in
            EventEditorSheet(route: route).environmentObject(store)
        }
        .confirmationDialog(
            "删除「\(pendingDelete?.title ?? "")」？",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let event = pendingDelete { store.deleteEvent(event.id) }
                pendingDelete = nil
            }
            Button("取消", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("此操作无法撤销。")
        }
    }

    private var sorted: [DayEvent] {
        let events = allEvents.filter { categoryFilter == nil || $0.resolvedCategory == categoryFilter }
        let upcoming = events.filter { LumiLogic.moment(for: $0, at: store.now).state != .passed }
            .sorted { LumiLogic.moment(for: $0, at: store.now).sortDate < LumiLogic.moment(for: $1, at: store.now).sortDate }
        let passed = events.filter { LumiLogic.moment(for: $0, at: store.now).state == .passed }
            .sorted { LumiLogic.moment(for: $0, at: store.now).sortDate > LumiLogic.moment(for: $1, at: store.now).sortDate }
        return upcoming + passed
    }

    private var allEvents: [DayEvent] {
        store.state.events.filter { $0.kind == .countdown }
    }

    private func planHeader(_ kind: EventKind) -> some View {
        HStack(alignment: .bottom, spacing: 10) {
            SectionTitle(
                kicker: kind == .countdown ? "COUNTDOWN" : "ANNIVERSARY",
                title: kind == .countdown ? "倒数日" : "纪念日",
                subtitle: kind == .countdown ? "把期待写进日历，让等待也有了形状。" : "每一个被记住的日子，都在悄悄发光。"
            )
            Button {
                editorRoute = .create(kind)
            } label: {
                Image(systemName: "plus")
                    .font(LumiTheme.font(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(LumiTheme.accentSolid))
                    .shadow(color: LumiTheme.accent.opacity(0.28), radius: 10, y: 5)
            }
            .buttonStyle(LumiPressStyle(scale: 0.9))
            .accessibilityLabel(kind == .countdown ? "新建倒数日" : "新建纪念日")
        }
    }
}

struct AnniversariesView: View {
    @EnvironmentObject private var store: LumiStore
    @State private var editorRoute: EventEditorRoute?
    @State private var pendingDelete: DayEvent?
    @State private var categoryFilter: LumiEventCategory?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .bottom, spacing: 10) {
                    SectionTitle(
                        kicker: "ANNIVERSARY",
                        title: "纪念日",
                        subtitle: "写下起点，拾光帮你数着第几天。"
                    )
                    Button {
                        editorRoute = .create(.anniversary)
                    } label: {
                        Image(systemName: "plus")
                            .font(LumiTheme.font(size: 17, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 42, height: 42)
                            .background(Circle().fill(LumiTheme.accentSolid))
                            .shadow(color: LumiTheme.accent.opacity(0.28), radius: 10, y: 5)
                    }
                    .buttonStyle(LumiPressStyle(scale: 0.9))
                    .accessibilityLabel("新建纪念日")
                }

                if !allEvents.isEmpty { EventCategoryChips(events: allEvents, selection: $categoryFilter) }

                if sorted.isEmpty {
                    EmptyStateView(
                        symbol: "heart.fill",
                        title: "值得纪念的日子，从一个开始",
                        message: "写下你们的第一次见面、一个重要的决定，或任何一想起来就会微笑的瞬间。"
                    ) {
                        Button {
                            editorRoute = .create(.anniversary)
                        } label: {
                            Label("记下第一个纪念日", systemImage: "plus")
                        }
                        .buttonStyle(LumiPrimaryButtonStyle())
                    }
                } else {
                    LazyVStack(spacing: 14) {
                        ForEach(sorted) { event in
                            EventCardView(
                                event: event,
                                onEdit: { editorRoute = .edit(event) },
                                onDelete: { pendingDelete = event }
                            )
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
        .padding(.bottom, LumiLayout.tabContentBottomClearance)
        }
        .lumiScrollMemory("days.anniversaries")
        .lumiScrollClock()
        .sheet(item: $editorRoute) { route in
            EventEditorSheet(route: route).environmentObject(store)
        }
        .confirmationDialog(
            "删除「\(pendingDelete?.title ?? "")」？",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除", role: .destructive) {
                if let event = pendingDelete { store.deleteEvent(event.id) }
                pendingDelete = nil
            }
            Button("取消", role: .cancel) { pendingDelete = nil }
        } message: {
            Text("此操作无法撤销。")
        }
    }

    private var sorted: [DayEvent] {
        allEvents
            .filter { categoryFilter == nil || $0.resolvedCategory == categoryFilter }
            .sorted {
                let a = LumiLogic.moment(for: $0, at: store.now)
                let b = LumiLogic.moment(for: $1, at: store.now)
                if (a.state == .anniversaryToday) != (b.state == .anniversaryToday) {
                    return a.state == .anniversaryToday
                }
                return a.sortDate < b.sortDate
            }
    }

    private var allEvents: [DayEvent] {
        store.state.events.filter { $0.kind == .anniversary }
    }
}

// MARK: - Event card

struct EventCardView: View {
    @EnvironmentObject private var store: LumiStore
    @EnvironmentObject private var clock: LumiClock
    @Environment(\.colorScheme) private var scheme
    @State private var detailOpen = false
    let event: DayEvent
    let onEdit: () -> Void
    let onDelete: () -> Void

    private var moment: Moment { LumiLogic.moment(for: event, at: clock.now) }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: event.kind.symbol)
                        .font(LumiTheme.font(size: 11, weight: .semibold))
                    Text(event.kind.title + (event.isSample ? L10n(" · 示例") : ""))
                        .font(LumiTheme.font(size: 11, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(event.primaryColor)
                .padding(.horizontal, 10)
                .frame(height: 27)
                .background(Capsule().fill(event.primaryColor.opacity(0.14)))

                Spacer()

                Button {
                    detailOpen = true
                } label: {
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(LumiTheme.font(size: 13, weight: .semibold))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                        .frame(width: 34, height: 30)
                        .background(Circle().fill(LumiTheme.card.opacity(0.62)))
                }
                .buttonStyle(LumiPressStyle())
                .accessibilityLabel(L10nFormat("查看「%@」详情", event.title))

                Button(action: onEdit) {
                    Image(systemName: "square.and.pencil")
                        .font(LumiTheme.font(size: 13, weight: .semibold))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                        .frame(width: 34, height: 30)
                        .background(Circle().fill(LumiTheme.card.opacity(0.62)))
                }
                .buttonStyle(LumiPressStyle())
                .accessibilityLabel(L10nFormat("编辑「%@」", event.title))

                Menu {
                    Button(action: onEdit) { Label("编辑", systemImage: "square.and.pencil") }
                    Button(role: .destructive, action: onDelete) { Label("删除", systemImage: "trash") }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(LumiTheme.font(size: 13, weight: .semibold))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                        .frame(width: 34, height: 30)
                        .background(Circle().fill(LumiTheme.card.opacity(0.62)))
                }
                .accessibilityLabel(L10nFormat("「%@」的更多操作", event.title))
            }

            Text(event.title)
                .font(LumiTheme.font(size: 24, weight: .bold, design: .rounded))
                .tracking(-0.4)
                .foregroundStyle(.primary)
                .lineLimit(2)
                .minimumScaleFactor(0.72)

            display

            if !event.note.isEmpty {
                Text(event.note)
                    .font(LumiTheme.font(size: 12.5))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let entries = event.entries, !entries.isEmpty {
                Button {
                    detailOpen = true
                } label: {
                    Label(L10nFormat("查看照片与日记 · %lld", entries.count), systemImage: "photo.on.rectangle")
                        .font(LumiTheme.font(size: 11.5, weight: .semibold))
                        .foregroundStyle(event.primaryColor)
                }
                .buttonStyle(LumiPressStyle(scale: 0.96))
            }

            footer
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lumiTintedCard([event.primaryColor, event.secondaryColor], corner: 26, padding: 18)
        .sheet(isPresented: $detailOpen) {
            EventDetailSheet(eventID: event.id).environmentObject(store)
        }
    }

    @ViewBuilder
    private var display: some View {
        if event.kind == .countdown {
            if moment.state == .passed {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(L10n(moment.days > 0 ? "已过" : "已抵达"))
                        .font(LumiTheme.font(size: 17, weight: .semibold, design: .rounded))
                    if moment.days > 0 {
                        Text("\(moment.days)")
                            .font(LumiTheme.font(size: 58, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText(countsDown: true))
                        Text("天")
                            .font(LumiTheme.font(size: 17, weight: .semibold, design: .rounded))
                    }
                }
                .foregroundStyle(LumiTheme.secondaryLabel)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(L10n(moment.days > 0 ? "还有" : "就在今天"))
                        .font(LumiTheme.font(size: 17, weight: .semibold, design: .rounded))
                    if moment.days > 0 {
                        Text("\(moment.days)")
                            .font(LumiTheme.font(size: 58, weight: .bold, design: .rounded))
                            .tracking(-1.4)
                            .monospacedDigit()
                            .contentTransition(.numericText(countsDown: true))
                        Text("天")
                            .font(LumiTheme.font(size: 17, weight: .semibold, design: .rounded))
                    }
                }
                .foregroundStyle(event.primaryColor)
                HStack(spacing: 12) {
                    timeUnit(moment.hours, "时")
                    timeUnit(moment.minutes, "分")
                    timeUnit(moment.seconds, "秒")
                }
                .padding(.top, 1)
            }
        } else {
            if moment.state == .anniversaryToday {
                Text(moment.years > 0 ? L10nFormat("今天 · 第 %lld 周年", moment.years) : L10n("今天，故事开始的第一天"))
                    .font(LumiTheme.font(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(event.primaryColor)
            } else if moment.state == .anniversaryNotStarted {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("还有").font(LumiTheme.font(size: 17, weight: .semibold, design: .rounded))
                    Text("\(moment.days)").font(LumiTheme.font(size: 58, weight: .bold, design: .rounded)).monospacedDigit()
                    Text("天开始").font(LumiTheme.font(size: 17, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(event.primaryColor)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("已经走过").font(LumiTheme.font(size: 15, weight: .semibold, design: .rounded))
                    Text("\(moment.elapsedDays)")
                        .font(LumiTheme.font(size: 58, weight: .bold, design: .rounded))
                        .tracking(-1.4)
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: false))
                    Text("天").font(LumiTheme.font(size: 17, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(event.primaryColor)
                Text(moment.years > 0 ? L10nFormat("距离 %lld 周年，还有 %lld 天", moment.years, moment.days) : L10nFormat("距离第一个纪念日，还有 %lld 天", moment.days))
                    .font(LumiTheme.font(size: 12.5, weight: .medium))
                    .foregroundStyle(LumiTheme.secondaryLabel)
            }
        }
    }

    private func timeUnit(_ value: Int, _ label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(String(format: "%02d", value))
                .font(LumiTheme.font(size: 14, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText(countsDown: true))
            Text(label)
                .font(LumiTheme.font(size: 10.5, weight: .medium))
                .foregroundStyle(LumiTheme.secondaryLabel)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Label(footerDate, systemImage: "calendar")
                    .font(LumiTheme.font(size: 11, weight: .medium))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                Spacer(minLength: 4)
                Text(footerLabel)
                    .font(LumiTheme.font(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(event.primaryColor)
            }
            if event.kind == .countdown && moment.state == .countdown {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(event.primaryColor.opacity(0.13))
                        Capsule()
                            .fill(LinearGradient(colors: event.displayColors, startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(4, proxy.size.width * countdownFraction))
                    }
                }
                .frame(height: 5)
            }
        }
        .padding(.top, 6)
    }

    private var countdownFraction: Double {
        let total = event.date.timeIntervalSince(event.createdAt)
        guard total > 0 else { return 0 }
        return min(1, max(0, clock.now.timeIntervalSince(event.createdAt) / total))
    }

    private var footerDate: String {
        if event.kind == .countdown {
            return LumiLogic.cnDate(event.date, includeYear: true, includeWeekday: true)
        }
        if moment.state == .anniversaryToday {
            return L10nFormat("始于 %@", LumiLogic.cnDate(event.date, includeYear: true))
        }
        return LumiLogic.cnDate(moment.targetDate, includeYear: true, includeWeekday: true)
    }

    private var footerLabel: String {
        if event.kind == .anniversary {
            if moment.state == .anniversaryToday { return L10n("今天就是纪念日") }
            if moment.state == .anniversaryNotStarted { return L10n("即将开始") }
            return moment.days > 0 ? L10nFormat("下一个纪念日还有 %lld 天", moment.days) : L10n("下一个纪念日就是今天")
        }
        if moment.state == .passed {
            return moment.days > 0 ? L10nFormat("已过去 %lld 天", moment.days) : L10n("已抵达")
        }
        return L10nFormat("已期待 %lld%%", Int(countdownFraction * 100))
    }
}

// MARK: - Editor sheet

struct EventEditorSheet: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.dismiss) private var dismiss
    let route: EventEditorRoute

    @State private var title: String
    @State private var kind: EventKind
    @State private var date: Date
    @State private var color: LumiColor
    @State private var customColor: Color
    @State private var usesCustomColor: Bool
    @State private var note: String
    @State private var category: LumiEventCategory
    @State private var strongReminder: Bool
    @State private var annual: Bool
    @State private var errorText: String?
    @State private var entries: [DiaryEntry]
    @State private var diaryDraft = ""
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var pendingPhoto: UIImage?
    @State private var pendingPhotoData: Data?
    @State private var pendingAssetID: String?
    @State private var diaryError: String?
    @State private var isPhotoLoading = false

    init(route: EventEditorRoute) {
        self.route = route
        switch route {
        case .edit(let event):
            _title = State(initialValue: event.title)
            _kind = State(initialValue: event.kind)
            _date = State(initialValue: event.date)
            _color = State(initialValue: event.color)
            _usesCustomColor = State(initialValue: event.customColorHex != nil)
            _customColor = State(initialValue: event.customColorHex.flatMap { Color(hex: $0) } ?? event.color.primary)
            _note = State(initialValue: event.note)
            _category = State(initialValue: event.resolvedCategory)
            _strongReminder = State(initialValue: event.strongReminder ?? false)
            _annual = State(initialValue: event.annual ?? false)
            _entries = State(initialValue: event.entries ?? [])
        case .create(let kind):
            _title = State(initialValue: "")
            _kind = State(initialValue: kind)
            let base = LumiLogic.calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date()
            _date = State(initialValue: kind == .countdown ? base : Date())
            _color = State(initialValue: .rose)
            _usesCustomColor = State(initialValue: false)
            _customColor = State(initialValue: LumiColor.rose.primary)
            _note = State(initialValue: "")
            _category = State(initialValue: kind == .anniversary ? .anniversary : .life)
            _strongReminder = State(initialValue: false)
            _annual = State(initialValue: false)
            _entries = State(initialValue: [])
        }
    }

    private var isNew: Bool {
        if case .create = route { return true }
        return false
    }

    /// Files owned by this draft before editing. They are removed only after a
    /// successful save and only if no remaining diary entry references them.
    /// This makes Cancel non-destructive for legacy photo copies.
    private var originalPhotoFileNames: Set<String> {
        guard case .edit(let event) = route else { return [] }
        return Set((event.entries ?? []).compactMap(\.photoFileName))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("类型", selection: $kind) {
                        ForEach(EventKind.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)
                    .tint(LumiTheme.accent)

                    Text(L10n(kind == .countdown ? "给未来的某个日子，留一份期待。" : "记住一个起点，拾光帮你数着第几天。"))
                        .font(LumiTheme.font(size: 12))
                        .foregroundStyle(LumiTheme.secondaryLabel)

                    if kind == .countdown {
                        Toggle(isOn: $annual) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("每年重复").font(LumiTheme.font(size: 13.5, weight: .semibold))
                                Text("例如新年：1 月 1 日过去后，自动倒数下一年的 1 月 1 日。")
                                    .font(LumiTheme.font(size: 10.5))
                                    .foregroundStyle(LumiTheme.secondaryLabel)
                            }
                        }
                        .tint(LumiTheme.accent)
                        .padding(.horizontal, 4)
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        fieldLabel("分类")
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(LumiEventCategory.allCases) { item in
                                    let selected = category == item
                                    Button {
                                        category = item
                                        if store.state.settings.haptics { LumiFeedback.selection() }
                                    } label: {
                                        HStack(spacing: 5) {
                                            Image(systemName: item.symbol)
                                            Text(item.title)
                                        }
                                        .font(LumiTheme.font(size: 12.5, weight: .semibold))
                                        .foregroundStyle(selected ? Color.white : LumiTheme.secondaryLabel)
                                        .padding(.horizontal, 12)
                                        .frame(minHeight: 36)
                                        .background(Capsule().fill(selected ? LumiTheme.accentSolid : LumiTheme.raised.opacity(0.72)))
                                    }
                                    .buttonStyle(LumiPressStyle(scale: 0.94))
                                    .accessibilityLabel(L10nFormat("分类：%@%@", item.title, selected ? L10n("，已选中") : ""))
                                }
                            }
                        }
                        Text("分类只用于整理和筛选，不会影响倒数计算。")
                            .font(LumiTheme.font(size: 10.5))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                        Toggle(isOn: $strongReminder) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("强提醒")
                                    .font(LumiTheme.font(size: 13.5, weight: .semibold))
                                Text("在 14 / 7 / 5 / 3 / 2 / 1 天前及当天早上 9 点提醒（需开启消息提醒）。")
                                    .font(LumiTheme.font(size: 10.5))
                                    .foregroundStyle(LumiTheme.secondaryLabel)
                            }
                        }
                        .tint(LumiTheme.accent)
                    }
                    .padding(16)
                    .background(formCard)

                    VStack(alignment: .leading, spacing: 8) {
                        fieldLabel("名字")
                        TextField(L10n(kind == .countdown ? "比如：2027 · 新年" : "比如：与美好相遇"), text: $title)
                            .font(LumiTheme.font(size: 18, weight: .semibold, design: .rounded))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                        Divider().overlay(LumiTheme.stroke)
                        HStack(spacing: 8) {
                            Image(systemName: "calendar")
                                .font(LumiTheme.font(size: 14, weight: .semibold))
                                .foregroundStyle(LumiTheme.accentForeground)
                            Text("日期与时间")
                                .font(LumiTheme.font(size: 14, weight: .medium))
                            Spacer(minLength: 4)
                            DatePicker("", selection: $date, displayedComponents: [.date, .hourAndMinute])
                                .labelsHidden()
                                .tint(LumiTheme.accent)
                                .accessibilityLabel("日期与时间")
                        }
                    }
                    .padding(16)
                    .background(formCard)

                    VStack(alignment: .leading, spacing: 10) {
                        fieldLabel("颜色")
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 8) {
                            ForEach(LumiColor.allCases) { swatch in
                                Button {
                                    color = swatch
                                    customColor = swatch.primary
                                    usesCustomColor = false
                                    if store.state.settings.haptics { LumiFeedback.selection() }
                                } label: {
                                    ZStack {
                                        Circle()
                                            .fill(LinearGradient(colors: swatch.colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                                            .frame(width: 34, height: 34)
                                        if !usesCustomColor && color == swatch {
                                            Image(systemName: "checkmark")
                                                .font(LumiTheme.font(size: 12, weight: .bold))
                                                .foregroundStyle(.white)
                                                .shadow(color: .black.opacity(0.25), radius: 2)
                                        }
                                    }
                                    .padding(5)
                                    .background(
                                        Circle().strokeBorder(!usesCustomColor && color == swatch ? swatch.primary : Color.clear, lineWidth: 2)
                                    )
                                    .scaleEffect(!usesCustomColor && color == swatch ? 1.06 : 1)
                                    .animation(.spring(response: 0.26, dampingFraction: 0.72), value: color)
                                }
                                .buttonStyle(LumiPressStyle(scale: 0.9))
                                .accessibilityLabel(L10nFormat("颜色：%@%@", swatch.name, !usesCustomColor && color == swatch ? L10n("，已选中") : ""))
                            }
                        }
                        HStack(spacing: 10) {
                            ColorPicker(
                                "自定义日子颜色",
                                selection: Binding(
                                    get: { customColor },
                                    set: {
                                        customColor = $0
                                        usesCustomColor = true
                                        if store.state.settings.haptics { LumiFeedback.selection() }
                                    }
                                ),
                                supportsOpacity: false
                            )
                            .font(LumiTheme.font(size: 13, weight: .semibold))
                            .tint(LumiTheme.accent)
                            if usesCustomColor {
                                Button("恢复预设") {
                                    usesCustomColor = false
                                    customColor = color.primary
                                }
                                .font(LumiTheme.font(size: 12, weight: .semibold))
                                .foregroundStyle(LumiTheme.accentForeground)
                            }
                        }
                        Text(usesCustomColor ? L10n("已选：自定义颜色") : L10nFormat("已选：%@", color.name))
                            .font(LumiTheme.font(size: 11, weight: .medium))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                    }
                    .padding(16)
                    .background(formCard)

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            fieldLabel("备注（可选）")
                            Spacer()
                            Text("\(note.count)/180")
                                .font(LumiTheme.font(size: 10, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(LumiTheme.secondaryLabel)
                        }
                        ZStack(alignment: .topLeading) {
                            if note.isEmpty {
                                Text("写下一点想记住的细节…")
                                    .font(LumiTheme.font(size: 14))
                                    .foregroundStyle(LumiTheme.tertiaryLabel)
                                    .padding(.top, 8)
                                    .padding(.leading, 5)
                                    .allowsHitTesting(false)
                            }
                            TextEditor(text: $note)
                                .font(LumiTheme.font(size: 14))
                                .frame(minHeight: 78, maxHeight: 112)
                                .scrollContentBackground(.hidden)
                                .background(Color.clear)
                        }
                    }
                    .padding(16)
                    .background(formCard)

                    VStack(alignment: .leading, spacing: 12) {
                        fieldLabel("照片与日记（可选）")
                        if entries.isEmpty {
                            Text("给这个日子留一点文字，或者一张照片。以后翻开时，它会记得当时的温度。")
                                .font(LumiTheme.font(size: 11.5))
                                .foregroundStyle(LumiTheme.secondaryLabel)
                                .fixedSize(horizontal: false, vertical: true)
                        } else {
                            ForEach(entries) { entry in
                                diaryEntryRow(entry)
                            }
                        }
                        Divider().overlay(LumiTheme.stroke)
                        ZStack(alignment: .topLeading) {
                            if diaryDraft.isEmpty {
                                Text("今天想记下什么？")
                                    .font(LumiTheme.font(size: 13))
                                    .foregroundStyle(LumiTheme.tertiaryLabel)
                                    .padding(.top, 8)
                                    .padding(.leading, 5)
                                    .allowsHitTesting(false)
                            }
                            TextEditor(text: $diaryDraft)
                                .font(LumiTheme.font(size: 13))
                                .frame(minHeight: 66, maxHeight: 100)
                                .scrollContentBackground(.hidden)
                                .background(Color.clear)
                        }
                        if let pendingPhoto {
                            HStack(spacing: 10) {
                                Image(uiImage: pendingPhoto)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 58, height: 58)
                                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                                Text("已选择照片，记得点「写进这一天」。")
                                    .font(LumiTheme.font(size: 11))
                                    .foregroundStyle(LumiTheme.secondaryLabel)
                                Spacer(minLength: 0)
                                Button("移除") {
                                    self.pendingPhoto = nil
                                    self.pendingPhotoData = nil
                                    self.pendingAssetID = nil
                                    self.selectedPhoto = nil
                                }
                                .font(LumiTheme.font(size: 11.5, weight: .semibold))
                                .foregroundStyle(Color.red)
                            }
                        }
                        HStack(spacing: 8) {
                            PhotosPicker(selection: $selectedPhoto, matching: .any(of: [.images, .videos])) {
                                Label(L10n(isPhotoLoading ? "读取中…" : "选择照片或视频"), systemImage: "photo.on.rectangle.angled")
                                    .font(LumiTheme.font(size: 12, weight: .semibold))
                                    .foregroundStyle(LumiTheme.accentForeground)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 36)
                                    .background(Capsule().fill(LumiTheme.accent.opacity(0.12)))
                            }
                            .disabled(isPhotoLoading)
                            Spacer(minLength: 0)
                            Button {
                                addDiaryEntry()
                            } label: {
                                Label("写进这一天", systemImage: "plus.bubble")
                                    .font(LumiTheme.font(size: 12, weight: .semibold))
                            }
                            .buttonStyle(LumiPressStyle(scale: 0.95))
                            .disabled(diaryDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && pendingPhotoData == nil && pendingAssetID == nil)
                            .opacity(diaryDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && pendingPhotoData == nil && pendingAssetID == nil ? 0.45 : 1)
                        }
                        if let diaryError {
                            Label(L10n(diaryError), systemImage: "exclamationmark.circle.fill")
                                .font(LumiTheme.font(size: 11, weight: .medium))
                                .foregroundStyle(Color.red)
                        }
                        Text("照片和视频都直接引用系统相册，不会在应用内重复保存；App 内备注只存在这台设备，不会写回照片或视频。")
                            .font(LumiTheme.font(size: 10))
                            .foregroundStyle(LumiTheme.tertiaryLabel)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(16)
                    .background(formCard)

                    if let errorText {
                        Label(L10n(errorText), systemImage: "exclamationmark.circle.fill")
                            .font(LumiTheme.font(size: 12, weight: .medium))
                            .foregroundStyle(Color.red)
                            .transition(.opacity.combined(with: .offset(y: -3)))
                    }

                    Button(action: save) {
                        Label(L10n(isNew ? (kind == .countdown ? "记下这个倒数日" : "记下这个纪念日") : "保存修改"), systemImage: "checkmark")
                    }
                    .buttonStyle(LumiPrimaryButtonStyle(fullWidth: true))
                    .padding(.top, 2)
                }
                .padding(.horizontal, 20)
                .padding(.top, 6)
                .padding(.bottom, 32)
                .animation(.snappy(duration: 0.28, extraBounce: 0), value: kind)
                .animation(.snappy(duration: 0.28, extraBounce: 0), value: color)
                .animation(.snappy(duration: 0.28, extraBounce: 0), value: errorText)
            }
            .background(LumiTheme.background.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .task(id: selectedPhoto) { await loadSelectedPhoto() }
            .navigationTitle(L10n(isNew ? "新建日子" : "编辑日子"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    LumiToolbarAction(title: "取消", symbol: "xmark", kind: .neutral) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    LumiToolbarAction(title: "保存", symbol: "checkmark", kind: .primary) { save() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(32)
        .onChange(of: title) { _, newValue in
            if newValue.count > 60 { title = String(newValue.prefix(60)) }
            if errorText != nil, !newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { errorText = nil }
        }
        .onChange(of: note) { _, newValue in
            if newValue.count > 180 { note = String(newValue.prefix(180)) }
        }
    }

    private func diaryEntryRow(_ entry: DiaryEntry) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if entry.photoAssetID != nil || entry.photoFileName != nil {
                LumiStoredImage(
                    assetID: entry.photoAssetID,
                    fileName: entry.photoFileName,
                    targetSize: CGSize(width: 180, height: 180)
                ) { image in
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                }
                    .frame(width: 62, height: 62)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(LumiLogic.localizedDateTime(entry.date))
                    .font(LumiTheme.font(size: 10, weight: .medium))
                    .foregroundStyle(LumiTheme.tertiaryLabel)
                if !entry.text.isEmpty {
                    Text(entry.text)
                        .font(LumiTheme.font(size: 13))
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 0)
            Button(role: .destructive) {
                entries.removeAll { $0.id == entry.id }
                if store.state.settings.haptics { LumiFeedback.selection() }
            } label: {
                Image(systemName: "trash")
                    .font(LumiTheme.font(size: 13, weight: .semibold))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(LumiPressStyle(scale: 0.9))
            .accessibilityLabel("删除这条日记")
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(LumiTheme.raised.opacity(0.55)))
    }

    private func loadSelectedPhoto() async {
        guard let item = selectedPhoto else { return }
        isPhotoLoading = true
        diaryError = nil
        pendingPhoto = nil
        pendingPhotoData = nil
        pendingAssetID = nil
        defer { isPhotoLoading = false }
        _ = await LumiPhotoLibrary.requestAccessIfNeeded()
        guard let assetID = item.itemIdentifier else {
            diaryError = "这张照片没有可引用的相册标识，请换一张系统相册照片。"
            return
        }
        guard let image = await LumiPhotoLibrary.requestImage(for: assetID, targetSize: CGSize(width: 900, height: 900)) else {
            diaryError = "需要允许拾光访问系统相册才能引用这张照片；不会在应用内另存副本。"
            return
        }
        pendingAssetID = assetID
        pendingPhoto = image
        pendingPhotoData = nil
    }

    private func addDiaryEntry() {
        let text = diaryDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || pendingAssetID != nil else { return }
        let fileName: String? = nil
        let assetID = pendingAssetID
        entries.append(DiaryEntry(text: text, photoFileName: fileName, photoAssetID: assetID))
        diaryDraft = ""
        pendingPhoto = nil
        pendingPhotoData = nil
        pendingAssetID = nil
        selectedPhoto = nil
        diaryError = nil
        if store.state.settings.haptics { LumiFeedback.selection() }
    }

    private var formCard: some View {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(LumiTheme.card)
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(L10n(text))
            .font(LumiTheme.font(size: 11, weight: .semibold, design: .rounded))
            .tracking(0.6)
            .foregroundStyle(LumiTheme.secondaryLabel)
    }

    private func save() {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            errorText = "先给这个日子起个名字吧。"
            LumiFeedback.warning(enabled: store.state.settings.haptics)
            return
        }
        let customHex: String? = usesCustomColor ? customColor.hexString() : nil
        var event: DayEvent
        switch route {
        case .create:
            event = DayEvent(title: trimmed, kind: kind, date: date, color: color, note: note, category: category, entries: entries.isEmpty ? nil : entries, strongReminder: strongReminder, annual: annual)
            event.customColorHex = customHex
        case .edit(let existing):
            event = existing
            event.title = trimmed
            event.kind = kind
            event.date = date
            event.color = color
            event.note = note
            event.category = category
            event.entries = entries.isEmpty ? nil : entries
            event.strongReminder = strongReminder
            event.annual = annual
            event.customColorHex = customHex
        }
        guard store.saveEvent(event, isNew: isNew) else {
            errorText = "这个日子没有保存成功，请检查存储空间后再试。"
            LumiFeedback.warning(enabled: store.state.settings.haptics)
            return
        }
        let referenced = Set(store.state.events.flatMap { event in
            (event.entries ?? []).compactMap(\.photoFileName)
        })
        for name in originalPhotoFileNames.subtracting(referenced) {
            LumiPhotoStore.remove(named: name)
        }
        dismiss()
    }
}

// MARK: - Featured picker

struct FeaturedPickerSheet: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 4) {
                    pickerRow(nil)
                    ForEach(events) { event in
                        pickerRow(event)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 26)
            }
            .background(LumiTheme.background.ignoresSafeArea())
            .navigationTitle("挑选首页主卡")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    LumiToolbarAction(title: "完成", symbol: "checkmark", kind: .primary) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(32)
    }

    private var events: [DayEvent] {
        let upcoming = store.state.events.filter { LumiLogic.moment(for: $0, at: store.now).state != .passed }
            .sorted { LumiLogic.moment(for: $0, at: store.now).sortDate < LumiLogic.moment(for: $1, at: store.now).sortDate }
        let passed = store.state.events.filter { LumiLogic.moment(for: $0, at: store.now).state == .passed }
            .sorted { LumiLogic.moment(for: $0, at: store.now).sortDate > LumiLogic.moment(for: $1, at: store.now).sortDate }
        return upcoming + passed
    }

    @ViewBuilder
    private func pickerRow(_ event: DayEvent?) -> some View {
        let selected = event == nil ? store.state.featuredEventID == nil : store.state.featuredEventID == event?.id
        let tint: Color = event?.primaryColor ?? LumiTheme.accent

        Button {
            store.chooseFeatured(event)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: event?.kind.symbol ?? "wand.and.stars")
                    .font(LumiTheme.font(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(tint.opacity(0.13)))

                VStack(alignment: .leading, spacing: 2) {
                    Text(event?.title ?? L10n("自动挑选"))
                        .font(LumiTheme.font(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(event == nil ? L10n("展示最近的一个值得期待的日子") : "\(event?.kind.title ?? "") · \(relativeDate(event))")
                        .font(LumiTheme.font(size: 11.5))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(LumiTheme.font(size: 20, weight: .semibold))
                    .foregroundStyle(selected ? LumiTheme.accentForeground : LumiTheme.tertiaryLabel)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .fill(selected ? LumiTheme.accent.opacity(0.10) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(LumiPressStyle(scale: 0.985))
        .accessibilityLabel((event?.title ?? L10n("自动挑选")) + (selected ? L10n("，已选中") : ""))
    }

    private func relativeDate(_ event: DayEvent?) -> String {
        guard let event else { return "" }
        let moment = LumiLogic.moment(for: event, at: store.now)
        if moment.state == .anniversaryToday { return L10n("今天") }
        if moment.state == .passed { return moment.days > 0 ? L10nFormat("已过 %lld 天", moment.days) : L10n("已抵达") }
        return moment.days > 0 ? L10nFormat("还有 %lld 天", moment.days) : L10n("就在今天")
    }
}

struct EventDetailSheet: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.dismiss) private var dismiss
    @State private var viewerItem: PhotoViewerItem?
    let eventID: UUID

    private var event: DayEvent? {
        store.state.events.first { $0.id == eventID }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let event {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            Text(event.kind.title + " · " + event.resolvedCategory.title)
                                .font(LumiTheme.font(size: 11, weight: .semibold, design: .rounded))
                                .foregroundStyle(event.primaryColor)
                            Text(event.title)
                                .font(LumiTheme.font(size: 28, weight: .bold, design: .rounded))
                            Text(LumiLogic.localizedDateTime(event.date, dateStyle: .long, timeStyle: .short))
                                .font(LumiTheme.font(size: 13))
                                .foregroundStyle(LumiTheme.secondaryLabel)
                            if !event.note.isEmpty {
                                Text(event.note)
                                    .font(LumiTheme.font(size: 14))
                                    .foregroundStyle(LumiTheme.secondaryLabel)
                            }
                            if let entries = event.entries, !entries.isEmpty {
                                ForEach(entries) { entry in
                                    VStack(alignment: .leading, spacing: 8) {
                                        if entry.photoAssetID != nil || entry.photoFileName != nil {
                                            LumiStoredImage(
                                                assetID: entry.photoAssetID,
                                                fileName: entry.photoFileName,
                                                targetSize: CGSize(width: 900, height: 900)
                                            ) { image in
                                                Button {
                                                    viewerItem = PhotoViewerItem(image: image)
                                                } label: {
                                                    Image(uiImage: image)
                                                        .resizable()
                                                        .scaledToFill()
                                                }
                                                .buttonStyle(.plain)
                                                .accessibilityLabel("查看大图")
                                            }
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 220)
                                            .clipped()
                                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                            .overlay(alignment: .bottomTrailing) {
                                                Image(systemName: "arrow.up.left.and.arrow.down.right")
                                                    .font(LumiTheme.font(size: 10, weight: .bold))
                                                    .foregroundStyle(.white)
                                                    .padding(7)
                                                    .background(Circle().fill(Color.black.opacity(0.45)))
                                                    .padding(8)
                                                    .allowsHitTesting(false)
                                            }
                                        }
                                        if !entry.text.isEmpty {
                                            Text(entry.text)
                                                .font(LumiTheme.font(size: 14))
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                        Text(LumiLogic.localizedDateTime(entry.date))
                                            .font(LumiTheme.font(size: 10))
                                            .foregroundStyle(LumiTheme.tertiaryLabel)
                                    }
                                    .padding(12)
                                    .lumiCard(corner: 20, padding: 0)
                                }
                            } else {
                                Text("还没有照片或日记。点编辑可以补上这一天的照片和文字。")
                                    .font(LumiTheme.font(size: 13))
                                    .foregroundStyle(LumiTheme.secondaryLabel)
                            }
                        }
                        .padding(20)
                    }
                } else {
                    Text("这个日子已经不存在了。")
                        .font(LumiTheme.font(size: 15))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
            }
            .background(LumiTheme.background.ignoresSafeArea())
            .navigationTitle("日子详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    LumiToolbarAction(title: "完成", symbol: "checkmark", kind: .primary) { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(32)
        .fullScreenCover(item: $viewerItem) { item in
            FullScreenPhotoViewer(image: item.image)
        }
    }

}
