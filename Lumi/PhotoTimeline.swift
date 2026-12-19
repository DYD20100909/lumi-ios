import Photos
import SwiftUI
import UIKit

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
    var allAssets: [PHAsset] = []
    var annotatedAssets: [PHAsset] = []
    var allIndex: [String: Int] = [:]
    var annotatedIndex: [String: Int] = [:]
    var annotatedCount = 0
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
    func rebuild(from state: AppState) {
        snapshot = LumiTimelineBuilder.make(assets: assets, state: state)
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
    static func make(assets: [PHAsset], state: AppState) -> LumiTimelineSnapshot {
        var diaryByAsset: [String: [TimelineDiaryNote]] = [:]
        for event in state.events {
            for entry in event.entries ?? [] {
                guard let assetID = entry.photoAssetID else { continue }
                let text = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                diaryByAsset[assetID, default: []].append(
                    TimelineDiaryNote(id: entry.id, eventID: event.id, eventTitle: event.title, text: text, date: entry.date)
                )
            }
        }
        for key in diaryByAsset.keys {
            diaryByAsset[key]?.sort { $0.date > $1.date }
        }
        let ownNotes = state.photoNotes ?? [:]
        let calendar = Calendar.current
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale(identifier: LumiLocalization.current.localeIdentifier)
        dateFormatter.dateStyle = .medium
        dateFormatter.timeStyle = .short
        let monthFormatter: DateFormatter?
        if LumiLocalization.current == .en {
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
        var allIndex: [String: Int] = [:]
        var annotatedIndex: [String: Int] = [:]
        var annotatedAssets: [PHAsset] = []

        for (index, asset) in assets.enumerated() {
            let id = asset.localIdentifier
            allIndex[id] = index
            let date = asset.creationDate ?? Date()
            let dateText = asset.creationDate.map { dateFormatter.string(from: $0) } ?? L10n("拍摄时间未知")
            let own = ownNotes[id]?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let diary = diaryByAsset[id] ?? []
            var summary: TimelineNoteSummary?
            if !own.isEmpty || !diary.isEmpty {
                let text: String
                let source: String
                if !own.isEmpty {
                    text = own
                    source = diary.isEmpty
                        ? L10n("照片备注")
                        : L10nFormat("照片备注 · 另有 %lld 条来自日子的日记", diary.count)
                } else {
                    text = diary.first?.text ?? ""
                    source = L10nFormat("日子日记 · %@", diary.first?.eventTitle ?? "")
                }
                summary = TimelineNoteSummary(text: text, source: source, diaryCount: diary.count)
            }
            var accessible = asset.creationDate.map { ", " + dateFormatter.string(from: $0) } ?? ""
            if let summary {
                accessible += L10nFormat("，备注：%@", summary.text)
            } else {
                accessible += L10n("，还没有备注")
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
        return LumiTimelineSnapshot(
            allMonths: allMonths,
            annotatedMonths: annotatedMonths,
            allAssets: assets,
            annotatedAssets: annotatedAssets,
            allIndex: allIndex,
            annotatedIndex: annotatedIndex,
            annotatedCount: annotatedAssets.count
        )
    }
}

/// Timeline of the user's real system Photos library. It stores only local
/// asset identifiers and small private notes; photos are never copied.
struct PhotoTimelineView: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = LumiPhotoTimelineModel()
    @State private var selection: TimelinePhotoSelection?
    @State private var showsOnlyAnnotated = false
    var isSheetRoot = false
    var asTab = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 2)

    private var displayedMonths: [TimelinePhotoMonth] {
        showsOnlyAnnotated ? model.snapshot.annotatedMonths : model.snapshot.allMonths
    }

    private var annotatedCount: Int {
        model.snapshot.annotatedCount
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                header
                switch model.status {
                case .authorized, .limited:
                    timelineContent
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
            .padding(.bottom, asTab ? 118 : 34)
        }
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
            model.rebuild(from: store.state)
        }
        .refreshable {
            await model.refresh()
            model.rebuild(from: store.state)
        }
        .onChange(of: store.state) { _, newState in
            model.rebuild(from: newState)
        }
        .onChange(of: showsOnlyAnnotated) { _, _ in
            model.resetPrefetch()
        }
        .onDisappear {
            model.resetPrefetch()
        }
        .sheet(item: $selection) { item in
            PhotoNoteDetailView(asset: item.asset)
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
                    Text(L10nFormat("%lld 张", model.assets.count))
                        .font(LumiTheme.font(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
            }
            Text("按拍摄时间浏览系统相册。照片下面会直接显示你写过的备注，也可以点「有备注」只看写过的照片；点开仍可继续写私有备注。照片留在系统相册，不会复制一份。")
                .font(LumiTheme.font(size: 12))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
            if model.status == .authorized || model.status == .limited, annotatedCount > 0 {
                HStack(spacing: 8) {
                    Image(systemName: "note.text")
                        .foregroundStyle(LumiTheme.accent)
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
                        .foregroundStyle(LumiTheme.accent)
                        .padding(.horizontal, 12)
                        .frame(height: 38)
                        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(LumiTheme.accent.opacity(0.1)))
                }
                .buttonStyle(LumiPressStyle(scale: 0.97))
                .padding(.top, 3)
            }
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
                    .foregroundStyle(LumiTheme.accent)
                Text("系统相册里还没有可显示的照片")
                    .font(LumiTheme.font(size: 15, weight: .semibold))
                Text("拍下一张，或者去系统设置里允许拾光访问照片。")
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
                        .foregroundStyle(LumiTheme.accent)
                    Text("还没有照片备注")
                        .font(LumiTheme.font(size: 16, weight: .bold, design: .rounded))
                    Text("回到「全部照片」，点开一张照片写下备注，它就会带着文字出现在这里。")
                        .font(LumiTheme.font(size: 12.5))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                        .multilineTextAlignment(.center)
                        .lineSpacing(2)
                    Button("查看全部照片") {
                        showsOnlyAnnotated = false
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
                                .buttonStyle(.plain)
                                .accessibilityLabel(L10nFormat("查看照片%@", item.accessibilityText))
                                .onAppear {
                                    model.noteVisible(item.id, annotatedOnly: showsOnlyAnnotated)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var filterBar: some View {
        HStack(spacing: 8) {
            Button {
                showsOnlyAnnotated = false
            } label: {
                Label(L10nFormat("全部照片 %lld", model.assets.count), systemImage: "photo.on.rectangle")
                    .font(LumiTheme.font(size: 12.5, weight: .semibold))
                    .foregroundStyle(showsOnlyAnnotated ? LumiTheme.secondaryLabel : Color.white)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(Capsule().fill(showsOnlyAnnotated ? LumiTheme.raised.opacity(0.72) : LumiTheme.accentSolid))
            }
            .buttonStyle(LumiPressStyle(scale: 0.96))
            Button {
                showsOnlyAnnotated = true
            } label: {
                Label(L10nFormat("有备注 %lld", annotatedCount), systemImage: "note.text")
                    .font(LumiTheme.font(size: 12.5, weight: .semibold))
                    .foregroundStyle(showsOnlyAnnotated ? Color.white : LumiTheme.secondaryLabel)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(Capsule().fill(showsOnlyAnnotated ? LumiTheme.accentSolid : LumiTheme.raised.opacity(0.72)))
            }
            .buttonStyle(LumiPressStyle(scale: 0.96))
            .disabled(annotatedCount == 0)
            .opacity(annotatedCount == 0 ? 0.55 : 1)
            Spacer(minLength: 0)
        }
    }

    private var permissionDenied: some View {
        VStack(spacing: 12) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(LumiTheme.font(size: 30, weight: .medium))
                .foregroundStyle(LumiTheme.accent)
            Text("需要允许访问系统相册")
                .font(LumiTheme.font(size: 17, weight: .bold, design: .rounded))
            Text("拾光只读取照片显示时间轴，不会上传、也不会把照片再保存一份。你可以在系统设置里选择「有限访问」或「完全访问」。")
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
                    model.rebuild(from: store.state)
                }
            }
            .font(LumiTheme.font(size: 12, weight: .semibold))
            .foregroundStyle(LumiTheme.accent)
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
                            .foregroundStyle(LumiTheme.accent)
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
                            .foregroundStyle(LumiTheme.accent)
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
}

struct PhotoNoteDetailView: View {
    let asset: PHAsset
    @EnvironmentObject private var store: LumiStore
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var draft = ""
    @State private var didLoad = false
    @State private var viewerItem: PhotoViewerItem?
    @FocusState private var editorFocused: Bool

    private var assetID: String { asset.localIdentifier }
    private var existingNote: LumiPhotoNote? { store.photoNote(for: assetID) }
    private var relatedDiaryNotes: [TimelineDiaryNote] { store.photoDiaryNotes(for: assetID) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    photo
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
            .navigationTitle("照片与备注")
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
            image = await LumiPhotoLibrary.requestFullImage(for: assetID)
        }
        .fullScreenCover(item: $viewerItem) { item in
            FullScreenPhotoViewer(image: item.image)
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
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .frame(minHeight: 210, maxHeight: 460)
        .overlay(alignment: .topTrailing) {
            if let image {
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
            Image(systemName: "photo")
                .font(LumiTheme.font(size: 14, weight: .semibold))
                .foregroundStyle(LumiTheme.accent)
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
                Text("只属于这张照片的备注")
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
                        draft = ""
                        store.setPhotoNote(assetID: assetID, text: "")
                        editorFocused = false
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
                .foregroundStyle(LumiTheme.accent)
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
    }
}
