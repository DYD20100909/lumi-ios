import Photos
import SwiftUI
import UIKit

struct TimelinePhotoSelection: Identifiable {
    let asset: PHAsset
    var id: String { asset.localIdentifier }
}

struct TimelinePhotoMonth: Identifiable {
    let id: String
    let title: String
    let assets: [PHAsset]
}

@MainActor
final class LumiPhotoTimelineModel: ObservableObject {
    @Published var assets: [PHAsset] = []
    @Published var status: PHAuthorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Published var isLoading = false

    func refresh() async {
        isLoading = true
        defer { isLoading = false }
        let state = await LumiPhotoLibrary.requestAccessIfNeeded()
        status = state
        guard state == .authorized || state == .limited else {
            assets = []
            return
        }
        assets = LumiPhotoLibrary.fetchImageAssets()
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
    var isSheetRoot = false

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 3), count: 3)

    private var months: [TimelinePhotoMonth] {
        let calendar = Calendar.current
        var buckets: [String: [PHAsset]] = [:]
        for asset in model.assets {
            let date = asset.creationDate ?? Date()
            let year = calendar.component(.year, from: date)
            let month = calendar.component(.month, from: date)
            let key = String(format: "%04d-%02d", year, month)
            buckets[key, default: []].append(asset)
        }
        return buckets.keys.sorted(by: >).map { key in
            let parts = key.split(separator: "-")
            let title: String
            if parts.count == 2 {
                if LumiLocalization.current == .en {
                    let formatter = DateFormatter()
                    formatter.locale = Locale(identifier: "en_US")
                    formatter.dateFormat = "MMMM yyyy"
                    let date = calendar.date(from: DateComponents(year: Int(parts[0]), month: Int(parts[1]), day: 1)) ?? Date()
                    title = formatter.string(from: date)
                } else {
                    title = "\(parts[0])年\(Int(parts[1]) ?? 0)月"
                }
            } else {
                title = key
            }
            return TimelinePhotoMonth(id: key, title: title, assets: buckets[key] ?? [])
        }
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
            .padding(.bottom, 34)
        }
        .background(LumiTheme.background.ignoresSafeArea())
        .navigationTitle("照片时间轴")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isSheetRoot {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
            }
        }
        .task { await model.refresh() }
        .refreshable { await model.refresh() }
        .sheet(item: $selection) { item in
            PhotoNoteDetailView(asset: item.asset)
                .environmentObject(store)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("我的照片时间轴")
                    .font(LumiTheme.font(size: 25, weight: .bold, design: .rounded))
                Spacer()
                if model.status == .authorized || model.status == .limited {
                    Text(L10nFormat("%lld 张", model.assets.count))
                        .font(LumiTheme.font(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
            }
            Text("按拍摄时间浏览系统相册；点开照片可以写一条只有拾光能看见的备注。照片仍留在系统相册，不会在应用内另存一份。")
                .font(LumiTheme.font(size: 12))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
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
        } else if months.isEmpty {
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
            ForEach(months) { month in
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        Text(month.title)
                            .font(LumiTheme.font(size: 15, weight: .bold, design: .rounded))
                        Text("· \(month.assets.count)")
                            .font(LumiTheme.font(size: 10, weight: .medium, design: .rounded))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                    }
                    LazyVGrid(columns: columns, spacing: 3) {
                        ForEach(month.assets, id: \.localIdentifier) { asset in
                            Button {
                                selection = TimelinePhotoSelection(asset: asset)
                            } label: {
                                TimelinePhotoThumbnail(
                                    assetID: asset.localIdentifier,
                                    hasNote: store.photoNote(for: asset.localIdentifier) != nil
                                )
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L10nFormat("查看照片%@", noteAccessibility(asset)))
                        }
                    }
                }
            }
        }
    }

    private func noteAccessibility(_ asset: PHAsset) -> String {
        let note = store.photoNote(for: asset.localIdentifier)
        var value = asset.creationDate.map { ", " + LumiLogic.localizedDate($0) } ?? ""
        if let note, !note.text.isEmpty { value += L10n("，有备注") }
        return value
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
                Task { await model.refresh() }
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

struct TimelinePhotoThumbnail: View {
    let assetID: String
    let hasNote: Bool
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(LumiTheme.raised)
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .clipped()
                } else {
                    ProgressView().controlSize(.mini).tint(LumiTheme.secondaryLabel)
                }
                if hasNote {
                    Image(systemName: "note.text")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Color.black.opacity(0.58)))
                        .padding(4)
                        .accessibilityHidden(true)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .task(id: assetID) {
                image = await LumiPhotoLibrary.requestImage(
                    for: assetID,
                    targetSize: CGSize(width: max(160, proxy.size.width * 2.2), height: max(160, proxy.size.height * 2.2))
                )
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

struct PhotoNoteDetailView: View {
    let asset: PHAsset
    @EnvironmentObject private var store: LumiStore
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var draft = ""
    @State private var didLoad = false
    @FocusState private var editorFocused: Bool

    private var assetID: String { asset.localIdentifier }
    private var existingNote: LumiPhotoNote? { store.photoNote(for: assetID) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    photo
                    metadata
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
                    Button("关闭") { dismiss() }
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("保存") { save() }
                        .fontWeight(.semibold)
                        .foregroundStyle(LumiTheme.accent)
                }
            }
        }
        .task {
            guard !didLoad else { return }
            didLoad = true
            draft = existingNote?.text ?? ""
            image = await LumiPhotoLibrary.requestFullImage(for: assetID)
        }
    }

    private var photo: some View {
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

    private func save() {
        store.setPhotoNote(assetID: assetID, text: draft)
        editorFocused = false
    }
}
