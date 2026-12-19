import SwiftUI
import Photos

// MARK: - Timeline view mode and filters

enum TimelineViewMode: String, CaseIterable, Identifiable {
    case timeline
    case calendar

    var id: String { rawValue }
    var title: String { L10n(self == .timeline ? "时间轴" : "日历") }
    var symbol: String { self == .timeline ? "clock.arrow.circlepath" : "calendar" }
}

enum TimelineFilter: String, CaseIterable, Identifiable {
    case all, photos, videos, noted, events, diary, focus

    var id: String { rawValue }

    static let timelineOptions: [TimelineFilter] = [.all, .photos, .videos, .noted]
    static let calendarOptions: [TimelineFilter] = [.all, .events, .diary, .photos, .videos, .noted, .focus]

    var title: String {
        switch self {
        case .all: return L10n("全部")
        case .photos: return L10n("照片")
        case .videos: return L10n("视频")
        case .noted: return L10n("有备注")
        case .events: return L10n("日子")
        case .diary: return L10n("日记")
        case .focus: return L10n("专注")
        }
    }

    var symbol: String {
        switch self {
        case .all: return "square.grid.2x2.fill"
        case .photos: return "photo.fill"
        case .videos: return "video.fill"
        case .noted: return "note.text"
        case .events: return "calendar"
        case .diary: return "book.closed.fill"
        case .focus: return "timer"
        }
    }
}

struct TimelineModeSwitch: View {
    @Binding var mode: TimelineViewMode
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            ForEach(TimelineViewMode.allCases) { item in
                let selected = mode == item
                Button {
                    guard mode != item else { return }
                    if reduceMotion {
                        mode = item
                    } else {
                        withAnimation(.snappy(duration: 0.24, extraBounce: 0)) { mode = item }
                    }
                } label: {
                    Label(item.title, systemImage: item.symbol)
                        .font(LumiTheme.font(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(selected ? LumiTheme.accentForeground : LumiTheme.secondaryLabel)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: 38)
                        .background(Capsule().fill(selected ? LumiTheme.card : Color.clear))
                        .overlay(Capsule().strokeBorder(selected ? LumiTheme.stroke : Color.clear, lineWidth: 0.8))
                        .shadow(color: selected ? .black.opacity(0.07) : .clear, radius: 6, y: 2)
                }
                .buttonStyle(LumiPressStyle(scale: 0.96))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Capsule().fill(LumiTheme.raised.opacity(0.8)))
        .overlay(Capsule().strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
    }
}

struct TimelineFilterChip: View {
    let filter: TimelineFilter
    let isSelected: Bool
    var count: Int? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(count.map { "\(filter.title) \($0)" } ?? filter.title, systemImage: filter.symbol)
                .font(LumiTheme.font(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(isSelected ? Color.white : LumiTheme.secondaryLabel)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(Capsule().fill(isSelected ? LumiTheme.accentSolid : LumiTheme.raised.opacity(0.72)))
                .overlay(Capsule().strokeBorder(isSelected ? Color.clear : LumiTheme.stroke, lineWidth: 0.8))
        }
        .buttonStyle(LumiPressStyle(scale: 0.96))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Calendar day data

struct TimelineCalendarDiaryItem: Identifiable {
    let id: UUID
    let eventID: UUID
    let eventTitle: String
    let text: String
    let date: Date
    let photoAssetID: String?
}

struct TimelineCalendarDaySelection: Identifiable {
    let date: Date
    let filter: TimelineFilter

    var id: String { LumiLogic.dateKey(date) + "|" + filter.rawValue }
}

struct TimelineCalendarDayData {
    let date: Date
    var events: [DayEvent] = []
    var diaries: [TimelineCalendarDiaryItem] = []
    var photos: [TimelinePhotoItem] = []
    var videos: [TimelinePhotoItem] = []
    var annotatedMedia: [TimelinePhotoItem] = []
    var focus: DayStat = DayStat()

    var hasFocus: Bool { focus.sessions > 0 || focus.focusSeconds > 0 }
    var isEmpty: Bool { events.isEmpty && diaries.isEmpty && photos.isEmpty && videos.isEmpty && annotatedMedia.isEmpty && !hasFocus }
}

enum TimelineCalendarLogic {
    static func eventOccurs(_ event: DayEvent, on date: Date) -> Bool {
        let calendar = LumiLogic.calendar
        let start = calendar.startOfDay(for: event.date)
        let day = calendar.startOfDay(for: date)
        guard day >= start else { return false }
        let recurring = event.kind == .anniversary || event.isAnnualCountdown
        guard recurring else { return calendar.isDate(start, inSameDayAs: day) }
        let startParts = calendar.dateComponents([.month, .day], from: start)
        let dayParts = calendar.dateComponents([.month, .day], from: day)
        guard startParts.month == dayParts.month else { return false }
        // Feb 29 anniversaries fall on the last day of February in common years.
        let monthLength = calendar.range(of: .day, in: .month, for: day)?.count ?? 28
        let clampedDay = min(startParts.day ?? 1, monthLength)
        return dayParts.day == clampedDay
    }

    static func dayData(
        for date: Date,
        snapshot: LumiTimelineSnapshot,
        events: [DayEvent],
        stats: [String: DayStat]
    ) -> TimelineCalendarDayData {
        let key = LumiLogic.dateKey(date)
        let media = snapshot.mediaDays[key] ?? []
        let annotated = media.filter { snapshot.annotatedIndex[$0.id] != nil }
        return TimelineCalendarDayData(
            date: date,
            events: events.filter { eventOccurs($0, on: date) },
            diaries: snapshot.diaryDays[key] ?? [],
            photos: media.filter { $0.asset.mediaType != .video },
            videos: media.filter { $0.asset.mediaType == .video },
            annotatedMedia: annotated,
            focus: stats[key] ?? DayStat()
        )
    }
}

// MARK: - Month calendar board

struct TimelineCalendarBoard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let snapshot: LumiTimelineSnapshot
    let events: [DayEvent]
    let stats: [String: DayStat]
    @Binding var filter: TimelineFilter
    let onSelectDay: (TimelineCalendarDaySelection) -> Void

    @State private var monthAnchor = Date()

    private var calendar: Calendar { LumiLogic.calendar }

    private var monthStart: Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: monthAnchor)) ?? monthAnchor
    }

    private var isCurrentMonth: Bool {
        calendar.isDate(monthStart, equalTo: Date(), toGranularity: .month)
    }

    var body: some View {
        let data = monthData()
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(TimelineFilter.calendarOptions) { option in
                        TimelineFilterChip(filter: option, isSelected: filter == option) {
                            filter = option
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                Button { shiftMonth(-1) } label: {
                    Image(systemName: "chevron.left")
                        .font(LumiTheme.font(size: 13, weight: .bold))
                        .foregroundStyle(LumiTheme.accentForeground)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(LumiTheme.card))
                        .overlay(Circle().strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
                }
                .buttonStyle(LumiPressStyle(scale: 0.92))
                .accessibilityLabel("上个月")

                Spacer(minLength: 4)
                VStack(spacing: 1) {
                    Text(monthTitle(monthStart))
                        .font(LumiTheme.font(size: 18, weight: .bold, design: .rounded))
                    Text("点一天，看当天的日子、日记、照片、视频与专注")
                        .font(LumiTheme.font(size: 10.5))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                        .multilineTextAlignment(.center)
                }
                Spacer(minLength: 4)

                Button { shiftMonth(1) } label: {
                    Image(systemName: "chevron.right")
                        .font(LumiTheme.font(size: 13, weight: .bold))
                        .foregroundStyle(LumiTheme.accentForeground)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(LumiTheme.card))
                        .overlay(Circle().strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
                }
                .buttonStyle(LumiPressStyle(scale: 0.92))
                .accessibilityLabel("下个月")
            }

            HStack(spacing: 4) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { _, symbol in
                    Text(symbol)
                        .font(LumiTheme.font(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                        .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 2)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                ForEach(Array(gridDays.enumerated()), id: \.offset) { _, date in
                    if let date {
                        TimelineCalendarDayCell(
                            date: date,
                            data: data[LumiLogic.dateKey(date)] ?? TimelineCalendarDayData(date: date),
                            filter: filter,
                            isToday: calendar.isDateInToday(date)
                        ) {
                            onSelectDay(TimelineCalendarDaySelection(date: date, filter: filter))
                        }
                    } else {
                        Color.clear.frame(height: 54)
                    }
                }
            }

            HStack(spacing: 8) {
                if !isCurrentMonth {
                    Button("回到本月") { monthAnchor = Date() }
                        .font(LumiTheme.font(size: 12, weight: .semibold))
                        .foregroundStyle(LumiTheme.accentForeground)
                        .buttonStyle(LumiPressStyle(scale: 0.95))
                }
                Spacer(minLength: 0)
                Text(L10nFormat("本月媒体 %lld · 日子 %lld · 日记 %lld", monthMediaCount(in: data), monthEventCount(in: data), monthDiaryCount(in: data)))
                    .font(LumiTheme.font(size: 10.5, weight: .medium))
                    .foregroundStyle(LumiTheme.secondaryLabel)
            }
            .padding(.top, 2)
        }
    }

    private func monthData() -> [String: TimelineCalendarDayData] {
        let date = monthStart
        guard let range = calendar.range(of: .day, in: .month, for: date) else { return [:] }
        var result: [String: TimelineCalendarDayData] = [:]
        for day in range {
            if let dayDate = calendar.date(byAdding: .day, value: day - 1, to: date) {
                result[LumiLogic.dateKey(dayDate)] = TimelineCalendarLogic.dayData(
                    for: dayDate, snapshot: snapshot, events: events, stats: stats
                )
            }
        }
        return result
    }

    private var gridDays: [Date?] {
        guard let range = calendar.range(of: .day, in: .month, for: monthStart) else { return [] }
        let leading = (calendar.component(.weekday, from: monthStart) - calendar.firstWeekday + 7) % 7
        let total = leading + range.count
        let cells = ((total + 6) / 7) * 7
        return (0..<cells).map { index in
            let day = index - leading + 1
            guard day >= 1, day <= range.count else { return nil }
            return calendar.date(byAdding: .day, value: day - 1, to: monthStart)
        }
    }

    private var weekdaySymbols: [String] {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: LumiLocalization.current.localeIdentifier)
        let symbols = formatter.veryShortWeekdaySymbols ?? ["S", "M", "T", "W", "T", "F", "S"]
        let offset = max(0, calendar.firstWeekday - 1)
        return (0..<7).map { symbols[(offset + $0) % 7] }
    }

    private func monthTitle(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: LumiLocalization.current.localeIdentifier)
        formatter.setLocalizedDateFormatFromTemplate("yMMMM")
        return formatter.string(from: date)
    }

    private func shiftMonth(_ delta: Int) {
        if let next = calendar.date(byAdding: .month, value: delta, to: monthStart) {
            if reduceMotion {
                monthAnchor = next
            } else {
                withAnimation(.snappy(duration: 0.25, extraBounce: 0)) { monthAnchor = next }
            }
        }
    }

    private func monthMediaCount(in data: [String: TimelineCalendarDayData]) -> Int {
        data.values.reduce(0) { $0 + $1.photos.count + $1.videos.count }
    }

    private func monthEventCount(in data: [String: TimelineCalendarDayData]) -> Int {
        data.values.reduce(0) { $0 + $1.events.count }
    }

    private func monthDiaryCount(in data: [String: TimelineCalendarDayData]) -> Int {
        data.values.reduce(0) { $0 + $1.diaries.count }
    }
}

struct TimelineCalendarDayCell: View {
    let date: Date
    let data: TimelineCalendarDayData
    let filter: TimelineFilter
    let isToday: Bool
    let action: () -> Void

    private var dayNumber: String {
        String(LumiLogic.calendar.component(.day, from: date))
    }

    private var markers: [Color] {
        switch filter {
        case .all:
            var colors: [Color] = []
            if !data.events.isEmpty { colors.append(.pink) }
            if !data.diaries.isEmpty { colors.append(.blue) }
            if !data.photos.isEmpty { colors.append(.teal) }
            if !data.videos.isEmpty { colors.append(.purple) }
            if !data.annotatedMedia.isEmpty { colors.append(.orange) }
            if data.hasFocus { colors.append(.green) }
            return colors
        case .events:
            return data.events.isEmpty ? [] : [.pink]
        case .diary:
            return data.diaries.isEmpty ? [] : [.blue]
        case .photos:
            return data.photos.isEmpty ? [] : [.teal]
        case .videos:
            return data.videos.isEmpty ? [] : [.purple]
        case .noted:
            return data.annotatedMedia.isEmpty ? [] : [.orange]
        case .focus:
            return data.hasFocus ? [.green] : []
        }
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Text(dayNumber)
                    .font(LumiTheme.font(size: 13, weight: isToday ? .bold : .medium, design: .rounded))
                    .foregroundStyle(isToday ? LumiTheme.accentForeground : Color.primary)
                HStack(spacing: 2) {
                    ForEach(Array(markers.enumerated()), id: \.offset) { _, color in
                        Circle().fill(color).frame(width: 4.5, height: 4.5)
                    }
                }
                .frame(height: 6)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .fill(isToday ? LumiTheme.accent.opacity(0.13) : LumiTheme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .strokeBorder(isToday ? LumiTheme.accent.opacity(0.36) : LumiTheme.stroke, lineWidth: isToday ? 1.2 : 0.8)
            )
            .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(LumiPressStyle(scale: 0.93))
        .accessibilityLabel(L10nFormat("%@ %@ 的记录", monthDayText(date), filter.title))
    }

    private func monthDayText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: LumiLocalization.current.localeIdentifier)
        formatter.setLocalizedDateFormatFromTemplate("MMMd")
        return formatter.string(from: date)
    }
}

// MARK: - Day detail

struct TimelineCalendarDayDetailView: View {
    let selection: TimelineCalendarDaySelection
    @ObservedObject var model: LumiPhotoTimelineModel
    @EnvironmentObject private var store: LumiStore
    @Environment(\.dismiss) private var dismiss
    @State private var mediaSelection: TimelinePhotoSelection?
    @State private var editingRoute: EventEditorRoute?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 2)

    private var data: TimelineCalendarDayData {
        TimelineCalendarLogic.dayData(
            for: selection.date,
            snapshot: model.snapshot,
            events: store.state.events,
            stats: store.state.stats
        )
    }

    private var mediaItems: [TimelinePhotoItem] {
        switch selection.filter {
        case .photos: return data.photos
        case .videos: return data.videos
        case .noted: return data.annotatedMedia
        case .all: return data.photos + data.videos
        default: return []
        }
    }

    private var showsEvents: Bool { selection.filter == .all || selection.filter == .events }
    private var showsDiary: Bool { selection.filter == .all || selection.filter == .diary }
    private var showsMedia: Bool { [.all, .photos, .videos, .noted].contains(selection.filter) }
    private var showsFocus: Bool { selection.filter == .all || selection.filter == .focus }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(LumiLogic.localizedDateTime(selection.date, dateStyle: .full, timeStyle: .none))
                            .font(LumiTheme.font(size: 23, weight: .bold, design: .rounded))
                            .fixedSize(horizontal: false, vertical: true)
                        Label(selection.filter.title, systemImage: selection.filter.symbol)
                            .font(LumiTheme.font(size: 11.5, weight: .semibold))
                            .foregroundStyle(LumiTheme.accentForeground)
                    }
                    .padding(.top, 4)

                    if showsEvents, !data.events.isEmpty { eventsSection }
                    if showsDiary, !data.diaries.isEmpty { diarySection }
                    if showsMedia, !mediaItems.isEmpty { mediaSection }
                    if showsFocus, data.hasFocus { focusSection }

                    if !hasVisibleContent {
                        VStack(spacing: 8) {
                            Image(systemName: "calendar")
                                .font(LumiTheme.font(size: 25, weight: .medium))
                                .foregroundStyle(LumiTheme.accentForeground)
                            Text("这一天没有符合当前筛选的记录")
                                .font(LumiTheme.font(size: 14, weight: .semibold))
                            Text("换一个筛选，或回到日历点另一天看看。")
                                .font(LumiTheme.font(size: 12))
                                .foregroundStyle(LumiTheme.secondaryLabel)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                        .lumiCard(corner: 22, padding: 14)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
            .background(LumiTheme.background.ignoresSafeArea())
            .navigationTitle("这一天的记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    LumiToolbarAction(title: "关闭", symbol: "xmark", kind: .neutral) { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(32)
        .sheet(item: $mediaSelection) { item in
            PhotoNoteDetailView(asset: item.asset)
                .environmentObject(store)
        }
        .sheet(item: $editingRoute) { route in
            EventEditorSheet(route: route)
                .environmentObject(store)
        }
    }

    private var hasVisibleContent: Bool {
        (showsEvents && !data.events.isEmpty) ||
        (showsDiary && !data.diaries.isEmpty) ||
        (showsMedia && !mediaItems.isEmpty) ||
        (showsFocus && data.hasFocus)
    }

    private var eventsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("日子", count: data.events.count, symbol: "calendar")
            ForEach(data.events) { event in
                Button {
                    editingRoute = .edit(event)
                } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: event.kind.symbol)
                            .font(LumiTheme.font(size: 13, weight: .semibold))
                            .foregroundStyle(LumiTheme.accentForeground)
                            .frame(width: 30, height: 30)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(LumiTheme.accent.opacity(0.12)))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(event.title)
                                .font(LumiTheme.font(size: 15, weight: .semibold, design: .rounded))
                                .foregroundStyle(.primary)
                            Text(event.kind.title + (event.isAnnualCountdown ? L10n(" · 每年重复") : ""))
                                .font(LumiTheme.font(size: 11, weight: .medium))
                                .foregroundStyle(LumiTheme.secondaryLabel)
                            if !event.note.isEmpty {
                                Text(event.note)
                                    .font(LumiTheme.font(size: 12))
                                    .foregroundStyle(LumiTheme.secondaryLabel)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(LumiTheme.font(size: 10, weight: .bold))
                            .foregroundStyle(LumiTheme.tertiaryLabel)
                            .padding(.top, 6)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(LumiTheme.card))
                    .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
                }
                .buttonStyle(LumiPressStyle(scale: 0.985))
            }
        }
    }

    private var diarySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("日记", count: data.diaries.count, symbol: "book.closed.fill")
            ForEach(data.diaries) { entry in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(entry.eventTitle)
                            .font(LumiTheme.font(size: 12.5, weight: .semibold))
                            .foregroundStyle(LumiTheme.accentForeground)
                        if entry.photoAssetID != nil {
                            Image(systemName: "photo")
                                .font(LumiTheme.font(size: 10, weight: .semibold))
                                .foregroundStyle(LumiTheme.secondaryLabel)
                        }
                        Spacer(minLength: 0)
                        Text(LumiLogic.hmString(entry.date))
                            .font(LumiTheme.font(size: 11, weight: .medium))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                    }
                    if !entry.text.isEmpty {
                        Text(entry.text)
                            .font(LumiTheme.font(size: 14))
                            .foregroundStyle(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(LumiTheme.card))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
            }
        }
    }

    private var mediaSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle(filterTitleForMedia, count: mediaItems.count, symbol: selection.filter == .videos ? "video.fill" : "photo.on.rectangle.angled")
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(mediaItems) { item in
                    Button {
                        mediaSelection = TimelinePhotoSelection(asset: item.asset)
                    } label: {
                        TimelinePhotoCard(
                            asset: item.asset,
                            dateText: item.dateText,
                            noteText: item.noteText,
                            noteSource: item.noteSource
                        )
                    }
                    .buttonStyle(LumiPressStyle(scale: 0.975))
                    .accessibilityLabel(L10nFormat(item.asset.mediaType == .video ? "查看视频%@" : "查看照片%@", item.accessibilityText))
                }
            }
        }
    }

    private var filterTitleForMedia: String {
        switch selection.filter {
        case .photos: return L10n("照片")
        case .videos: return L10n("视频")
        case .noted: return L10n("有备注")
        default: return L10n("照片与视频")
        }
    }

    private var focusSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionTitle("专注", count: 1, symbol: "timer")
            HStack(spacing: 12) {
                Image(systemName: "timer")
                    .font(LumiTheme.font(size: 17, weight: .semibold))
                    .foregroundStyle(LumiTheme.accentForeground)
                    .frame(width: 40, height: 40)
                    .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(LumiTheme.accent.opacity(0.12)))
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10nFormat("%lld 次专注", data.focus.sessions))
                        .font(LumiTheme.font(size: 15, weight: .semibold, design: .rounded))
                    Text(L10nFormat("共 %lld 分钟", data.focus.focusSeconds / 60))
                        .font(LumiTheme.font(size: 12))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(LumiTheme.card))
            .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
        }
    }

    private func sectionTitle(_ title: String, count: Int, symbol: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(LumiTheme.font(size: 12, weight: .semibold))
                .foregroundStyle(LumiTheme.accentForeground)
            Text(L10n(title))
                .font(LumiTheme.font(size: 14, weight: .bold, design: .rounded))
            Text("· \(count)")
                .font(LumiTheme.font(size: 11.5, weight: .medium))
                .foregroundStyle(LumiTheme.secondaryLabel)
            Spacer(minLength: 0)
        }
    }
}
