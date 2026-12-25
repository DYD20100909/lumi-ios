import Photos
import SwiftUI
import UIKit
import AVKit
import AVFoundation

struct TimelinePhotoSelection: Identifiable {
    let asset: PHAsset
    var id: String { asset.localIdentifier }
}

struct TimelinePhotoItem: Identifiable {
    let asset: PHAsset
    let dateText: String
    let noteText: String?
    let noteSource: String?
    let accessibilityText: String
    var id: String { asset.localIdentifier }
}

struct TimelinePhotoMonth: Identifiable {
    let id: String
    let title: String
    let items: [TimelinePhotoItem]
}

struct LumiTimelineSnapshot {
    var allMonths: [TimelinePhotoMonth] = []
    var annotatedMonths: [TimelinePhotoMonth] = []
    var photoMonths: [TimelinePhotoMonth] = []
    var videoMonths: [TimelinePhotoMonth] = []
    var allAssets: [PHAsset] = []
    var annotatedAssets: [PHAsset] = []
    var allIndex: [String: Int] = [:]
    var annotatedIndex: [String: Int] = [:]
    var annotatedCount = 0
    var photoCount = 0
    var videoCount = 0
    var mediaDays: [String: [TimelinePhotoItem]] = [:]
    var diaryDays: [String: [TimelineCalendarDiaryItem]] = [:]
    var diaryCount = 0
}

struct TimelineDiaryNote: Identifiable {
    let id: UUID
    let eventID: UUID
    let eventTitle: String
    let text: String
    let date: Date
}

struct TimelineNoteSummary {
    let text: String
    let source: String
    let diaryCount: Int
}

extension LumiStore {
    /// Diary notes whose photo is a system-library asset (not a legacy file).
    func photoDiaryNotes(for assetID: String) -> [TimelineDiaryNote] {
        var rows: [TimelineDiaryNote] = []
        for event in state.events {
            for entry in event.entries ?? [] where entry.photoAssetID == assetID {
                let text = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                rows.append(TimelineDiaryNote(id: entry.id, eventID: event.id, eventTitle: event.title, text: text, date: entry.date))
            }
        }
        return rows.sorted { $0.date > $1.date }
    }
}

@MainActor
final class LumiPhotoTimelineModel: ObservableObject {
    @Published var assets: [PHAsset] = []
    @Published var status: PHAuthorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Published var isLoading = false
    @Published private(set) var snapshot = LumiTimelineSnapshot()

    private var cachedAssets: [PHAsset] = []
    private var cachedRange: Range<Int>?
    private var cachedAnnotatedOnly = false
    private var rebuildGeneration = 0

    func refresh() async {
        isLoading = true
        defer { isLoading = false }
        let state = await LumiPhotoLibrary.requestAccessIfNeeded()
        status = state
        guard state == .authorized || state == .limited else {
            resetPrefetch()
            assets = []
            snapshot = LumiTimelineSnapshot()
            return
        }
        let fetched = await Task.detached(priority: .userInitiated) {
            LumiPhotoLibrary.fetchImageAssets()
        }.value
        resetPrefetch()
        assets = fetched
    }

    /// Rebuilds the precomputed timeline once per actual data change instead
    /// of recomputing notes for every photo on every SwiftUI body evaluation.
    /// Building date strings and accessibility labels for every photo in a
    /// large system library can take long enough to stall the main thread (and
    /// even trip the foreground watchdog) when the Timeline tab is opened.
    /// Keep that pure text work off the main actor and only publish the newest
    /// generation, so scrolling and tab switches stay responsive.
    func rebuild(from state: AppState) async {
        rebuildGeneration &+= 1
        let generation = rebuildGeneration
        let assets = self.assets
        let language = LumiLocalization.current
        let next = await Task.detached(priority: .userInitiated) {
            LumiTimelineBuilder.make(assets: assets, state: state, language: language)
        }.value
        guard !Task.isCancelled, generation == rebuildGeneration else { return }
        snapshot = next
    }

    /// Prefetch only a small window around the cells that are actually on
    /// screen.  The window moves as the person scrolls; old thumbnails are
    /// released through PhotoKit so they don't pile up in memory.
    func noteVisible(_ assetID: String, annotatedOnly: Bool) {
        let ordered = annotatedOnly ? snapshot.annotatedAssets : snapshot.allAssets
        let lookup = annotatedOnly ? snapshot.annotatedIndex : snapshot.allIndex
        guard let index = lookup[assetID], ordered.indices.contains(index) else { return }
        if cachedAnnotatedOnly != annotatedOnly { resetPrefetch() }
        if let range = cachedRange, range.contains(index), range.upperBound - index > 10 {
            return
        }
        let start = max(0, index - 6)
        let end = min(ordered.count, index + 24)
        guard start < end else { return }
        let window = start..<end
        if window == cachedRange, cachedAnnotatedOnly == annotatedOnly { return }
        let nextAssets = Array(ordered[window])
        if !cachedAssets.isEmpty {
            LumiPhotoLibrary.stopCachingTimelineThumbnails(for: cachedAssets)
        }
        LumiPhotoLibrary.startCachingTimelineThumbnails(for: nextAssets)
        cachedAssets = nextAssets
        cachedRange = window
        cachedAnnotatedOnly = annotatedOnly
    }

    func resetPrefetch() {
        if !cachedAssets.isEmpty {
            LumiPhotoLibrary.stopCachingTimelineThumbnails(for: cachedAssets)
        }
        cachedAssets = []
        cachedRange = nil
        cachedAnnotatedOnly = false
    }
}

private enum LumiTimelineBuilder {
    static func make(assets: [PHAsset], state: AppState, language: LumiLanguage) -> LumiTimelineSnapshot {
        var diaryByAsset: [String: [TimelineDiaryNote]] = [:]
        var diaryDays: [String: [TimelineCalendarDiaryItem]] = [:]
        var diaryCount = 0
        for event in state.events {
            for entry in event.entries ?? [] {
                let entryText = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !entryText.isEmpty || entry.photoAssetID != nil {
                    diaryDays[LumiLogic.dateKey(entry.date), default: []].append(
                        TimelineCalendarDiaryItem(
                            id: entry.id,
                            eventID: event.id,
                            eventTitle: event.title,
                            text: entryText,
                            date: entry.date,
                            photoAssetID: entry.photoAssetID
                        )
                    )
                    diaryCount += 1
                }
                guard let assetID = entry.photoAssetID else { continue }
                guard !entryText.isEmpty else { continue }
                diaryByAsset[assetID, default: []].append(
                    TimelineDiaryNote(id: entry.id, eventID: event.id, eventTitle: event.title, text: entryText, date: entry.date)
                )
            }
        }
        for key in diaryByAsset.keys {
            diaryByAsset[key]?.sort { $0.date > $1.date }
        }
        for key in diaryDays.keys {
            diaryDays[key]?.sort { $0.date > $1.date }
        }
        let ownNotes = state.photoNotes ?? [:]
        let calendar = LumiLogic.calendar
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: language.localeIdentifier)
        dateFormatter.dateStyle = .medium
        dateFormatter.timeStyle = .short
        let monthFormatter: DateFormatter?
        if language == .en {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US")
            formatter.dateFormat = "MMMM yyyy"
            monthFormatter = formatter
        } else {
            monthFormatter = nil
        }

        func monthKey(for date: Date) -> String {
            String(
                format: "%04d-%02d",
                calendar.component(.year, from: date),
                calendar.component(.month, from: date)
            )
        }
        func monthTitle(for key: String) -> String {
            let parts = key.split(separator: "-")
            guard parts.count == 2, let year = Int(parts[0]), let month = Int(parts[1]) else { return key }
            if let formatter = monthFormatter {
                let date = calendar.date(from: DateComponents(year: year, month: month, day: 1)) ?? Date()
                return formatter.string(from: date)
            }
            return "\(year)年\(month)月"
        }

        var allBuckets: [String: [TimelinePhotoItem]] = [:]
        var annotatedBuckets: [String: [TimelinePhotoItem]] = [:]
        var photoBuckets: [String: [TimelinePhotoItem]] = [:]
        var videoBuckets: [String: [TimelinePhotoItem]] = [:]
        var mediaDays: [String: [TimelinePhotoItem]] = [:]
        var allIndex: [String: Int] = [:]
        var annotatedIndex: [String: Int] = [:]
        var annotatedAssets: [PHAsset] = []
        var photoCount = 0
        var videoCount = 0

        for (index, asset) in assets.enumerated() {
            let id = asset.localIdentifier
            allIndex[id] = index
            let date = asset.creationDate ?? Date()
            let dateText = asset.creationDate.map { dateFormatter.string(from: $0) }
                ?? LumiLocalization.string("拍摄时间未知", language: language)
            let own = ownNotes[id]?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let diary = diaryByAsset[id] ?? []
            var summary: TimelineNoteSummary?
            if !own.isEmpty || !diary.isEmpty {
                let text: String
                let source: String
                if !own.isEmpty {
                    text = own
                    source = diary.isEmpty
                        ? LumiLocalization.string("照片备注", language: language)
                        : LumiLocalization.format("照片备注 · 另有 %lld 条来自日子的日记", language: language, diary.count)
                } else {
                    text = diary.first?.text ?? ""
                    source = LumiLocalization.format("日子日记 · %@", language: language, diary.first?.eventTitle ?? "")
                }
                summary = TimelineNoteSummary(text: text, source: source, diaryCount: diary.count)
            }
            var accessible = asset.creationDate.map { ", " + dateFormatter.string(from: $0) } ?? ""
            if let summary {
                accessible += LumiLocalization.format("，备注：%@", language: language, summary.text)
            } else {
                accessible += LumiLocalization.string("，还没有备注", language: language)
            }
            let item = TimelinePhotoItem(
                asset: asset,
                dateText: dateText,
                noteText: summary?.text,
                noteSource: summary?.source,
                accessibilityText: accessible
            )
            let key = monthKey(for: date)
            allBuckets[key, default: []].append(item)
            mediaDays[LumiLogic.dateKey(date), default: []].append(item)
            if asset.mediaType == .video {
                videoBuckets[key, default: []].append(item)
                videoCount += 1
            } else {
                photoBuckets[key, default: []].append(item)
                photoCount += 1
            }
            if summary != nil {
                annotatedBuckets[key, default: []].append(item)
                annotatedAssets.append(asset)
                annotatedIndex[id] = annotatedAssets.count - 1
            }
        }

        let allMonths = allBuckets.keys.sorted(by: >).map { key in
            TimelinePhotoMonth(id: key, title: monthTitle(for: key), items: allBuckets[key] ?? [])
        }
        let annotatedMonths = annotatedBuckets.keys.sorted(by: >).map { key in
            TimelinePhotoMonth(id: key, title: monthTitle(for: key), items: annotatedBuckets[key] ?? [])
        }
        let photoMonths = photoBuckets.keys.sorted(by: >).map { key in
            TimelinePhotoMonth(id: key, title: monthTitle(for: key), items: photoBuckets[key] ?? [])
        }
        let videoMonths = videoBuckets.keys.sorted(by: >).map { key in
            TimelinePhotoMonth(id: key, title: monthTitle(for: key), items: videoBuckets[key] ?? [])
        }
        return LumiTimelineSnapshot(
            allMonths: allMonths,
            annotatedMonths: annotatedMonths,
            photoMonths: photoMonths,
            videoMonths: videoMonths,
            allAssets: assets,
            annotatedAssets: annotatedAssets,
            allIndex: allIndex,
            annotatedIndex: annotatedIndex,
            annotatedCount: annotatedAssets.count,
            photoCount: photoCount,
            videoCount: videoCount,
            mediaDays: mediaDays,
            diaryDays: diaryDays,
            diaryCount: diaryCount
        )
    }
}

/// Timeline of the user's real system Photos library. It stores only local
/// asset identifiers and small private notes; photos are never copied.
struct PhotoTimelineView: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @Environment(\.lumiTabActive) private var tabActive
    @StateObject private var model = LumiPhotoTimelineModel()
    @State private var selection: TimelinePhotoSelection?
    @State private var selectedCalendarDay: TimelineCalendarDaySelection?
    @State private var filter: TimelineFilter = .all
    @State private var viewMode: TimelineViewMode = .timeline
    @State private var didLoadTimeline = false
    var isSheetRoot = false
    var asTab = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 2)

    private var displayedMonths: [TimelinePhotoMonth] {
        switch filter {
        case .noted: return model.snapshot.annotatedMonths
        case .photos: return model.snapshot.photoMonths
        case .videos: return model.snapshot.videoMonths
        default: return model.snapshot.allMonths
        }
    }

    private var annotatedCount: Int {
        model.snapshot.annotatedCount
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                header
                if model.status == .authorized || model.status == .limited {
                    TimelineModeSwitch(mode: $viewMode)
                }
                switch model.status {
                case .authorized, .limited:
                    if viewMode == .calendar {
                        calendarContent
                    } else {
                        timelineContent
                    }
                case .denied, .restricted:
                    permissionDenied
                default:
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small).tint(LumiTheme.accent)
                        Text("正在看看你的照片…")
                            .font(LumiTheme.font(size: 13))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.top, 40)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
        .padding(.bottom, asTab ? LumiLayout.tabContentBottomClearance : 34)
        }
        .lumiScrollMemory(asTab ? "timeline" : nil, ready: didLoadTimeline)
        .background(LumiTheme.background.ignoresSafeArea())
        .navigationTitle(asTab ? L10n("时间轴") : L10n("照片时间轴"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isSheetRoot {
                ToolbarItem(placement: .topBarLeading) {
                    LumiToolbarAction(title: "关闭", symbol: "xmark", kind: .neutral) { dismiss() }
                }
            }
        }
        .task {
            await model.refresh()
            await model.rebuild(from: store.state)
            didLoadTimeline = true
        }
        .refreshable {
            await model.refresh()
            await model.rebuild(from: store.state)
            didLoadTimeline = true
        }
        .onChange(of: store.state) { oldState, newState in
            // Keep a hidden cached tab quiet. Only the handful of fields the
            // timeline actually renders can change this snapshot; a focus
            // stepper tap or a todo checkbox must not rebuild thousands of
            // photo rows behind another tab.
            guard tabActive else { return }
            guard oldState.events != newState.events
                || oldState.photoNotes != newState.photoNotes
                || oldState.settings.language != newState.settings.language else { return }
            Task { await model.rebuild(from: newState) }
        }
        .onChange(of: tabActive) { _, active in
            if active {
                Task { await model.rebuild(from: store.state) }
            } else {
                model.resetPrefetch()
            }
        }
        .onChange(of: filter) { _, _ in
            model.resetPrefetch()
        }
        .onChange(of: viewMode) { _, newMode in
            model.resetPrefetch()
            if newMode == .timeline, !TimelineFilter.timelineOptions.contains(filter) {
                filter = .all
            }
        }
        .onDisappear {
            model.resetPrefetch()
        }
        .sheet(item: $selection) { item in
            PhotoNoteDetailView(asset: item.asset)
                .environmentObject(store)
        }
        .sheet(item: $selectedCalendarDay) { item in
            TimelineCalendarDayDetailView(selection: item, model: model)
                .environmentObject(store)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("我的时间轴")
                    .font(LumiTheme.font(size: 25, weight: .bold, design: .rounded))
                Spacer()
                if model.status == .authorized || model.status == .limited {
                    Text(L10nFormat("共 %lld 项", model.assets.count))
                        .font(LumiTheme.font(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
            }
            Text("按拍摄时间浏览系统相册里的照片和视频。照片与视频下面会显示你写过的备注；也可以切到日历，用日子、日记、照片、视频、专注等筛选翻看每一天。媒体留在系统相册，不会复制一份。")
                .font(LumiTheme.font(size: 12))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
            if model.status == .authorized || model.status == .limited, annotatedCount > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "note.text")
                        .foregroundStyle(LumiTheme.accentForeground)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10nFormat("你已给 %lld 张照片写了备注", annotatedCount))
                            .font(LumiTheme.font(size: 13, weight: .semibold, design: .rounded))
                        Text("有备注的照片会带上文字摘要，点一下能看完整内容并修改。")
                            .font(LumiTheme.font(size: 11.5))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(LumiTheme.accent.opacity(0.09)))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(LumiTheme.accent.opacity(0.24), lineWidth: 0.8))
            }
            if model.status == .limited {
                Button {
                    openSystemSettings()
                } label: {
                    Label("当前只可访问部分照片 · 点此管理", systemImage: "photo.badge.plus")
                        .font(LumiTheme.font(size: 12, weight: .semibold))
                        .foregroundStyle(LumiTheme.accentForeground)
                        .padding(.horizontal, 12)
                        .frame(height: 38)
                        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(LumiTheme.accent.opacity(0.1)))
                }
                .buttonStyle(LumiPressStyle(scale: 0.97))
                .padding(.top, 3)
            }
        }
    }

    private var calendarContent: some View {
        TimelineCalendarBoard(
            snapshot: model.snapshot,
            events: store.state.events,
            stats: store.state.stats,
            filter: $filter
        ) { day in
            selectedCalendarDay = day
        }
    }

    @ViewBuilder private var timelineContent: some View {
        if model.isLoading && model.assets.isEmpty {
            ProgressView("正在整理时间轴…")
                .font(LumiTheme.font(size: 13))
                .frame(maxWidth: .infinity)
                .padding(.top, 40)
        } else if model.assets.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(LumiTheme.font(size: 30, weight: .medium))
                    .foregroundStyle(LumiTheme.accentForeground)
                Text("系统相册里还没有可显示的照片或视频")
                    .font(LumiTheme.font(size: 15, weight: .semibold))
                Text("拍下一张照片或一段视频，或者去系统设置里允许拾光访问照片。")
                    .font(LumiTheme.font(size: 12))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 44)
            .lumiCard(corner: 22, padding: 14)
        } else {
            filterBar
            if displayedMonths.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "note.text")
                        .font(LumiTheme.font(size: 30, weight: .medium))
                        .foregroundStyle(LumiTheme.accentForeground)
                    Text("没有符合当前筛选的内容")
                        .font(LumiTheme.font(size: 16, weight: .bold, design: .rounded))
                    Text("换一个筛选，看看全部照片和视频；点开一张照片或一段视频，也能写下只属于它的备注。")
                        .font(LumiTheme.font(size: 12.5))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                        .multilineTextAlignment(.center)
                        .lineSpacing(2)
                    Button("查看全部") {
                        filter = .all
                    }
                    .buttonStyle(LumiPrimaryButtonStyle(fullWidth: true))
                }
                .padding(18)
                .frame(maxWidth: .infinity)
                .lumiCard(corner: 22, padding: 0)
            } else {
                ForEach(displayedMonths) { month in
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 6) {
                            Text(month.title)
                                .font(LumiTheme.font(size: 17, weight: .bold, design: .rounded))
                            Text("· \(month.items.count)")
                                .font(LumiTheme.font(size: 12, weight: .medium, design: .rounded))
                                .foregroundStyle(LumiTheme.secondaryLabel)
                        }
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(month.items) { item in
                                Button {
                                    selection = TimelinePhotoSelection(asset: item.asset)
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
                                .onAppear {
                                    model.noteVisible(item.id, annotatedOnly: filter == .noted)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(TimelineFilter.timelineOptions) { option in
                    TimelineFilterChip(
                        filter: option,
                        isSelected: filter == option,
                        count: timelineFilterCount(option)
                    ) {
                        filter = option
                    }
                    .disabled(timelineFilterCount(option) == 0 && option != .all)
                    .opacity(timelineFilterCount(option) == 0 && option != .all ? 0.45 : 1)
                }
            }
        }
    }

    private func timelineFilterCount(_ option: TimelineFilter) -> Int {
        switch option {
        case .photos: return model.snapshot.photoCount
        case .videos: return model.snapshot.videoCount
        case .noted: return model.snapshot.annotatedCount
        default: return model.snapshot.allAssets.count
        }
    }

    private var permissionDenied: some View {
        VStack(spacing: 12) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(LumiTheme.font(size: 30, weight: .medium))
                .foregroundStyle(LumiTheme.accentForeground)
            Text("需要允许访问系统相册")
                .font(LumiTheme.font(size: 17, weight: .bold, design: .rounded))
            Text("拾光只读取照片和视频显示时间轴，不会上传、也不会把照片或视频再保存一份。你可以在系统设置里选择「有限访问」或「完全访问」。")
                .font(LumiTheme.font(size: 12.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
            Button {
                openSystemSettings()
            } label: {
                Label("打开系统设置", systemImage: "gearshape.fill")
            }
            .buttonStyle(LumiPrimaryButtonStyle(fullWidth: true))
            Button("已经允许了，重新检查") {
                Task {
                    await model.refresh()
                    await model.rebuild(from: store.state)
                    didLoadTimeline = true
                }
            }
            .font(LumiTheme.font(size: 12, weight: .semibold))
            .foregroundStyle(LumiTheme.accentForeground)
        }
        .padding(18)
        .lumiCard(corner: 22, padding: 0)
    }

    private func openSystemSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            openURL(url)
        }
    }
}

struct TimelinePhotoCard: View {
    let asset: PHAsset
    let dateText: String
    let noteText: String?
    let noteSource: String?
    @State private var image: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            GeometryReader { proxy in
                ZStack(alignment: .bottomLeading) {
                    Rectangle().fill(LumiTheme.raised)
                    if let image {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .clipped()
                    } else {
                        ProgressView().controlSize(.small).tint(LumiTheme.secondaryLabel)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    if let noteText, !noteText.isEmpty {
                        Label("有备注", systemImage: "note.text.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color.black.opacity(0.62)))
                            .padding(8)
                            .accessibilityHidden(true)
                    }
                    if asset.mediaType == .video {
                        HStack(spacing: 4) {
                            Image(systemName: "play.fill")
                            Text(Self.videoDuration(asset.duration))
                        }
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.black.opacity(0.58)))
                        .padding(8)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .accessibilityHidden(true)
                    }
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipped()

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Image(systemName: "clock")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                    Text(dateText)
                        .font(LumiTheme.font(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                    Spacer(minLength: 0)
                    if let noteText, !noteText.isEmpty {
                        Image(systemName: "note.text.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(LumiTheme.accentForeground)
                    }
                }
                if let noteText, !noteText.isEmpty {
                    Text(noteText)
                        .font(LumiTheme.font(size: 13.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if let noteSource {
                        Text(noteSource)
                            .font(LumiTheme.font(size: 11.5, weight: .medium))
                            .foregroundStyle(LumiTheme.accentForeground)
                            .lineLimit(1)
                    }
                } else {
                    Text("点开写一条私有备注")
                        .font(LumiTheme.font(size: 12))
                        .foregroundStyle(LumiTheme.tertiaryLabel)
                        .lineLimit(1)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(LumiTheme.card))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .task(id: asset.localIdentifier) {
            image = nil
            let loaded = await LumiPhotoLibrary.requestImage(
                for: asset.localIdentifier,
                targetSize: LumiPhotoLibrary.timelineThumbnailSize
            )
            guard !Task.isCancelled else { return }
            image = loaded
        }
    }

    private static func videoDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

struct PhotoNoteDetailView: View {
    let asset: PHAsset
    @EnvironmentObject private var store: LumiStore
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var draft = ""
    @State private var didLoad = false
    @State private var viewerItem: PhotoViewerItem?
    @State private var confirmClearNote = false
    @FocusState private var editorFocused: Bool

    private var assetID: String { asset.localIdentifier }
    private var isVideo: Bool { asset.mediaType == .video }
    private var existingNote: LumiPhotoNote? { store.photoNote(for: assetID) }
    private var relatedDiaryNotes: [TimelineDiaryNote] { store.photoDiaryNotes(for: assetID) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    mediaSection
                    metadata
                    if !relatedDiaryNotes.isEmpty {
                        diaryNotesSection
                    }
                    noteEditor
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(LumiTheme.background.ignoresSafeArea())
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(isVideo ? "视频与备注" : "照片与备注")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    LumiToolbarAction(title: "关闭", symbol: "xmark", kind: .neutral) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    LumiToolbarAction(title: "保存", symbol: "checkmark", kind: .primary) { save() }
                }
            }
        }
        .task {
            guard !didLoad else { return }
            didLoad = true
            draft = existingNote?.text ?? ""
            if !isVideo {
                image = await LumiPhotoLibrary.requestFullImage(for: assetID)
            }
        }
        .fullScreenCover(item: $viewerItem) { item in
            FullScreenPhotoViewer(image: item.image)
        }
        .confirmationDialog("清除这条照片备注？", isPresented: $confirmClearNote, titleVisibility: .visible) {
            Button("清除", role: .destructive) {
                draft = ""
                store.setPhotoNote(assetID: assetID, text: "")
                editorFocused = false
                dismiss()
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("备注会被永久清除，无法恢复；系统相册中的照片或视频不会被删除。")
        }
    }

    @ViewBuilder private var mediaSection: some View {
        if isVideo {
            TimelineVideoPlayerView(asset: asset)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 210, maxHeight: 460)
                .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.black))
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
                .accessibilityLabel("播放视频")
        } else {
            photo
        }
    }

    private var photo: some View {
        Button {
            if let image { viewerItem = PhotoViewerItem(image: image) }
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(LumiTheme.raised)
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                } else {
                    ProgressView().tint(LumiTheme.accent)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(LumiPressStyle(scale: 0.985))
        .frame(maxWidth: .infinity)
        .frame(minHeight: 210, maxHeight: 460)
        .overlay(alignment: .topTrailing) {
            if image != nil {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(Color.black.opacity(0.45)))
                    .padding(10)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityLabel("放大照片")
        .accessibilityHint(L10n("打开全屏照片，可双指捏合放大"))
    }

    private var metadata: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: isVideo ? "video" : "photo")
                .font(LumiTheme.font(size: 14, weight: .semibold))
                .foregroundStyle(LumiTheme.accentForeground)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(LumiTheme.accent.opacity(0.12)))
            VStack(alignment: .leading, spacing: 3) {
                Text(asset.creationDate.map { LumiLogic.localizedDateTime($0, dateStyle: .long, timeStyle: .short) } ?? L10n("拍摄时间未知"))
                    .font(LumiTheme.font(size: 14, weight: .semibold))
                    Text(L10nFormat("%lld × %lld · 来自系统相册 · 仅在拾光里添加备注", asset.pixelWidth, asset.pixelHeight))
                    .font(LumiTheme.font(size: 10.5))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                if let note = existingNote {
                    Text(L10nFormat("上次编辑：%@", LumiLogic.localizedDateTime(note.updatedAt)))
                        .font(LumiTheme.font(size: 9.5))
                        .foregroundStyle(LumiTheme.tertiaryLabel)
                }
            }
        }
    }

    private var noteEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                    Text(L10n(isVideo ? "只属于这段视频的备注" : "只属于这张照片的备注"))
                    .font(LumiTheme.font(size: 14, weight: .bold, design: .rounded))
                Spacer()
                Text("\(draft.count)/1000")
                    .font(LumiTheme.font(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(LumiTheme.secondaryLabel)
            }
            ZStack(alignment: .topLeading) {
                if draft.isEmpty {
                    Text("写下当时的心情、和谁在一起，或者一句只有自己懂的话…")
                        .font(LumiTheme.font(size: 14))
                        .foregroundStyle(LumiTheme.tertiaryLabel)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 9)
                        .allowsHitTesting(false)
                }
                TextEditor(text: $draft)
                    .font(LumiTheme.font(size: 14))
                    .scrollContentBackground(.hidden)
                    .focused($editorFocused)
                    .frame(minHeight: 126)
                    .padding(.horizontal, 2)
                    .onChange(of: draft) { _, newValue in
                        if newValue.count > 1000 { draft = String(newValue.prefix(1000)) }
                    }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(LumiTheme.card))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
            Text("备注保存在拾光自己的数据里，不会写回照片，也不会出现在系统相册的说明中。换一台设备或清除 App 数据后不会恢复。")
                .font(LumiTheme.font(size: 10.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button {
                    save()
                } label: {
                    Label("保存备注", systemImage: "checkmark.circle.fill")
                }
                .buttonStyle(LumiPrimaryButtonStyle(fullWidth: true))
                if existingNote != nil {
                    Button(role: .destructive) {
                        confirmClearNote = true
                    } label: {
                        Image(systemName: "trash")
                            .font(LumiTheme.font(size: 14, weight: .semibold))
                            .foregroundStyle(Color.red)
                            .frame(width: 46, height: 46)
                            .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Color.red.opacity(0.08)))
                    }
                    .buttonStyle(LumiPressStyle(scale: 0.94))
                    .accessibilityLabel("清除备注")
                }
            }
        }
        .padding(14)
        .lumiCard(corner: 22, padding: 0)
    }

    private var diaryNotesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("来自日子日记的照片记录", systemImage: "book.closed.fill")
                .font(LumiTheme.font(size: 14, weight: .bold, design: .rounded))
                .foregroundStyle(LumiTheme.accentForeground)
            ForEach(relatedDiaryNotes) { note in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Text(note.eventTitle)
                            .font(LumiTheme.font(size: 13, weight: .semibold))
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(LumiLogic.localizedDate(note.date))
                            .font(LumiTheme.font(size: 11))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                    }
                    Text(note.text)
                        .font(LumiTheme.font(size: 14))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(LumiTheme.raised.opacity(0.62)))
            }
            Text("这些文字来自你写在某个日子里的照片日记；下面的私有备注是单独写给这张照片的。两者都会只保存在拾光里。")
                .font(LumiTheme.font(size: 11.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .lumiCard(corner: 22, padding: 0)
    }

    private func save() {
        store.setPhotoNote(assetID: assetID, text: draft)
        editorFocused = false
        dismiss()
    }
}

/// PhotoKit-backed playback for video assets that remain in the system library.
/// The player is recreated per asset and paused when its row leaves the screen.
struct TimelineVideoPlayerView: View {
    let asset: PHAsset
    @State private var player: AVPlayer?
    @State private var didFail = false

    var body: some View {
        ZStack {
            Color.black
            if let player {
                VideoPlayer(player: player)
            } else if didFail {
                VStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 22, weight: .semibold))
                    Text("视频暂时无法加载")
                        .font(LumiTheme.font(size: 12, weight: .semibold))
                }
                .foregroundStyle(.white.opacity(0.9))
            } else {
                ProgressView().tint(.white)
            }
        }
        .task(id: asset.localIdentifier) {
            await load()
        }
        .onDisappear {
            player?.pause()
        }
    }

    private func load() async {
        didFail = false
        // A recording session left behind by voice input, or the default
        // ambient category, can mute a VideoPlayer. Explicitly use the
        // playback/movie category so the video's own soundtrack is audible
        // even when the ring/silent switch is set to silent.
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback, options: [.allowAirPlay, .allowBluetoothA2DP])
            try session.setActive(true)
        } catch {
            // Keep the player usable; it may still play through the current
            // route if the session cannot be changed.
        }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .automatic
        let avAsset: AVAsset? = await withCheckedContinuation { continuation in
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { avAsset, _, _ in
                continuation.resume(returning: avAsset)
            }
        }
        guard !Task.isCancelled else { return }
        if let avAsset {
            let nextPlayer = AVPlayer(playerItem: AVPlayerItem(asset: avAsset))
            nextPlayer.isMuted = false
            nextPlayer.volume = 1
            player = nextPlayer
        } else {
            didFail = true
        }
    }
}
