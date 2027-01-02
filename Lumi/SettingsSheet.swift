import SwiftUI
import UIKit
import UniformTypeIdentifiers

private struct PendingStateImport: Identifiable {
    let id = UUID()
    let backup: LumiBackupImport
}

struct SettingsSheet: View {
    @EnvironmentObject private var store: LumiStore
    @EnvironmentObject private var cloud: LumiCloudManager
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var confirmReset = false
    @State private var exportShare: ExportShareItem?
    @State private var isExporting = false
    @State private var showBackupImporter = false
    @State private var isReadingBackup = false
    @State private var backupReadToken = 0
    @State private var pendingImport: PendingStateImport?

    private enum Section: Int, CaseIterable {
        case appearance, language, cloud, support, feedback, privacy, widgets, data, calendar, online, about
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 19) {
                    ForEach(Section.allCases, id: \.self) { section in
                        sectionView(section)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .background(LumiTheme.background.ignoresSafeArea())
            .navigationTitle("设置")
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
        .onAppear { store.refreshNotificationPermissionState() }
        .background(LumiInterfaceStyleBridge(style: uiOverrideStyle).frame(width: 0, height: 0))
        .alert("重置所有数据？", isPresented: $confirmReset) {
            Button("取消", role: .cancel) {}
            Button("重置", role: .destructive) { store.resetAll() }
        } message: {
            Text("所有日子、待办、专注记录、本机照片副本、聊天记录与设置都会回到初始状态，且无法撤销。锁屏密码、面容 ID 与 DeepSeek API Key 会保留，可在各自位置关闭或清除。")
        }
        .sheet(item: $exportShare) { item in
            LumiExportActivityView(url: item.url)
        }
        .fileImporter(
            isPresented: $showBackupImporter,
            // Accept every data file instead of only UTType.json. Files saved
            // through third-party / iCloud providers can arrive with a
            // provider-specific UTI; the strict .json filter made those rows
            // impossible to tap even though the payload was a valid Lumi
            // backup. The decoder below is the real validation.
            allowedContentTypes: [.data],
            allowsMultipleSelection: false
        ) { result in
            handleBackupImport(result)
        }
        .confirmationDialog(
            "用这个备份替换当前内容？",
            isPresented: Binding(
                get: { pendingImport != nil },
                set: { if !$0 { pendingImport = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("导入并替换", role: .destructive) {
                if let pendingImport {
                    store.applyImportedState(pendingImport.backup)
                }
                pendingImport = nil
            }
            Button("取消", role: .cancel) { pendingImport = nil }
        } message: {
            Text("会替换当前所有日子、待办、专注统计、设置、AI 对话与照片备注，且无法撤销。当前状态会在本机保留一份回滚副本。备份中的本机照片副本会恢复；找不到对应系统照片的照片备注会自动跳过。锁屏密码、面容 ID、API Key 与系统相册原图不受影响。")
        }
        // Keep the lock cover inside the sheet's own presentation. A lock
        // triggered while registering for Lumi Cloud must not dismiss this
        // sheet; otherwise the NavigationStack returns to 设置 → 外观 and the
        // registration fields are gone after Face ID.
        .fullScreenCover(isPresented: $store.isLocked) {
            PasscodeLockView()
                .environmentObject(store)
        }
        // RootView's privacy cover cannot cover a UIKit sheet. Cover the
        // sheet's own content while it is inactive/backgrounded.
        .overlay {
            if scenePhase != .active && !store.isLocked {
                LumiPrivacyCover()
                    .transition(.opacity)
            }
        }
    }

    private func handleBackupImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            NSLog("LumiBackup: picker returned %ld URL(s)", urls.count)
            guard let url = urls.first else { return }
            if let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
               size > LumiBackupPackage.maximumFileBytes {
                let megabytes = LumiBackupPackage.maximumFileBytes / (1024 * 1024)
                store.showToast(L10nFormat("备份文件超过 %lld MB，无法作为拾光备份读取。", megabytes), symbol: "exclamationmark.triangle.fill", error: true)
                return
            }
            backupReadToken += 1
            let token = backupReadToken
            isReadingBackup = true
            let scoped = url.startAccessingSecurityScopedResource()
            NSLog("LumiBackup: file scope=%d", scoped ? 1 : 0)
            Task {
                let data = await readBackupFile(at: url)
                if scoped { url.stopAccessingSecurityScopedResource() }
                guard token == backupReadToken else { return }
                isReadingBackup = false
                guard let data else {
                    store.showToast("没能读取这份备份文件。如果是 iCloud Drive 里的文件，请在「文件」App 里等云朵下载完成后再试。", symbol: "exclamationmark.triangle.fill", error: true)
                    return
                }
                guard data.count <= LumiBackupPackage.maximumFileBytes else {
                    let megabytes = LumiBackupPackage.maximumFileBytes / (1024 * 1024)
                    store.showToast(L10nFormat("备份文件超过 %lld MB，无法作为拾光备份读取。", megabytes), symbol: "exclamationmark.triangle.fill", error: true)
                    return
                }
                NSLog("LumiBackup: read %ld bytes", data.count)
                // 5 MB of photos plus base64 can take long enough to drop
                // frames. Read/resolve the file provider and decode the full
                // package off the main actor; only publish the confirmation
                // sheet back on the main actor.
                let imported = await Task.detached(priority: .userInitiated) {
                    LumiStore.decodeBackup(data)
                }.value
                guard let imported else {
                    store.showToast("这个文件不是拾光导出的有效备份。", symbol: "exclamationmark.triangle.fill", error: true)
                    return
                }
                pendingImport = PendingStateImport(backup: imported)
            }
        case .failure(let error):
            NSLog("LumiBackup: picker failed: %@", error.localizedDescription)
            store.showToast("没能打开备份文件。", symbol: "exclamationmark.triangle.fill", error: true)
        }
    }

    /// File-provider URLs (especially iCloud Drive) must be opened through a
    /// security scope and a file coordinator. Reading/downloading a backup can
    /// take seconds, so the whole operation runs off the main actor instead of
    /// freezing the picker for the watchdog to kill.
    private func readBackupFile(at url: URL) async -> Data? {
        await Task.detached(priority: .userInitiated) {
            if let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey]),
               values.isUbiquitousItem == true {
                try? FileManager.default.startDownloadingUbiquitousItem(at: url)
                let initial = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus
                NSLog("LumiBackup: iCloud item initial status=%@", String(describing: initial))
                if !(initial == .current || initial == .downloaded) {
                    // startDownloadingUbiquitousItem is asynchronous on older
                    // iOS releases. Wait (off the main actor) for the provider
                    // to materialise the file instead of reading the dataless
                    // placeholder and reporting a false read failure.
                    for _ in 0..<160 {
                        if Task.isCancelled { break }
                        try? await Task.sleep(nanoseconds: 250_000_000)
                        let status = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus
                        if status == .current || status == .downloaded { break }
                    }
                    let final = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus
                    NSLog("LumiBackup: iCloud wait finished status=%@", String(describing: final))
                }
            }
            var data: Data?
            var coordinatorError: NSError?
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinatorError) { availableURL in
                data = try? Data(contentsOf: availableURL, options: .mappedIfSafe)
            }
            if data == nil {
                NSLog("LumiBackup: coordinated read failed: %@", coordinatorError?.localizedDescription ?? "no error")
                data = try? Data(contentsOf: url, options: .mappedIfSafe)
            }
            return data
        }.value
    }

    /// Build each card inside ForEach so LazyVStack can instantiate only the
    /// cards that are actually on screen. Directly listing eight computed
    /// properties in the stack evaluated every card's body (including the old
    /// export encoding) on every Settings body pass.
    @ViewBuilder private func sectionView(_ section: Section) -> some View {
        switch section {
        case .appearance: appearanceCard
        case .language: languageCard
        case .cloud: cloudCard
        case .support: supportCard
        case .feedback: feedbackCard
        case .privacy: privacyCard
        case .widgets: widgetsCard
        case .data: dataCard
        case .calendar: calendarCard
        case .online: onlineCard
        case .about: aboutCard
        }
    }

    private var uiOverrideStyle: UIUserInterfaceStyle {
        switch store.state.settings.appearance {
        case .dark: return .dark
        case .light: return .light
        case .system: return .unspecified
        }
    }

    private var appearanceCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionLabel("外观", symbol: "circle.lefthalf.filled")
            Picker("外观", selection: Binding(
                get: { store.state.settings.appearance },
                set: { store.setAppearance($0) }
            )) {
                ForEach(LumiAppearance.allCases) { appearance in
                    Text(appearance.title).tag(appearance)
                }
            }
            .pickerStyle(.segmented)
            .tint(LumiTheme.accent)
            Text("跟随系统会在浅色与深色之间自动切换；也可以随时固定一种喜欢的模样。")
                .font(LumiTheme.font(size: 12.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
            Divider().overlay(LumiTheme.stroke)
            Text("强调色")
                .font(LumiTheme.font(size: 12, weight: .bold, design: .rounded))
                .tracking(0.6)
                .foregroundStyle(LumiTheme.secondaryLabel)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 8) {
                ForEach(Array(accentPresets.enumerated()), id: \.offset) { _, preset in
                    let selected = (store.state.settings.accentHex ?? LumiTheme.defaultAccentHex).uppercased() == preset.hex
                    Button {
                        store.setAccentColor(preset.hex)
                    } label: {
                        ZStack {
                            Circle()
                                .fill(Color(hex: preset.hex) ?? LumiTheme.accent)
                                .frame(width: 30, height: 30)
                            if selected {
                                Image(systemName: "checkmark")
                                    .font(LumiTheme.font(size: 12, weight: .bold))
                                    .foregroundStyle(.white)
                                    .shadow(color: .black.opacity(0.25), radius: 2)
                            }
                        }
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(LumiTheme.raised.opacity(0.7)))
                        .overlay(Circle().strokeBorder(selected ? presetColor(preset.hex) : Color.clear, lineWidth: 2))
                    }
                    .buttonStyle(LumiPressStyle(scale: 0.88))
                    .accessibilityLabel(L10nFormat("强调色：%@%@", L10n(preset.name), selected ? L10n("，已选中") : ""))
                }
            }
            ColorPicker(
                "调色盘 · 自定义颜色",
                selection: Binding(
                    get: { Color(hex: store.state.settings.accentHex ?? LumiTheme.defaultAccentHex) ?? LumiTheme.accent },
                    set: { store.setAccentColor($0.hexString()) }
                ),
                supportsOpacity: false
            )
            .font(LumiTheme.font(size: 13, weight: .medium))
            .tint(LumiTheme.accent)
            Text("底色会跟随浅色 / 深色自动适配；你选的颜色会用在按钮、进度环、专注光和今日热点上。")
                .font(LumiTheme.font(size: 12.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
            Divider().overlay(LumiTheme.stroke)
            Text("界面字体")
                .font(LumiTheme.font(size: 12, weight: .bold, design: .rounded))
                .tracking(0.6)
                .foregroundStyle(LumiTheme.secondaryLabel)
            // Six choices are a compact choice set, not a carousel. The old
            // horizontal strip clipped the sixth option at the screen edge and
            // gave no cue that it could scroll. Show all six in two rows.
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(LumiFontChoice.allCases) { choice in
                    let selected = (store.state.settings.fontChoice ?? .system) == choice
                    Button {
                        store.setFontChoice(choice)
                    } label: {
                        VStack(spacing: 2) {
                            Text(choice.title)
                                .font(LumiTheme.font(size: 16, weight: .semibold, choice: choice))
                            Text("拾光 日子")
                                .font(LumiTheme.font(size: 11, choice: choice))
                                .foregroundStyle(LumiTheme.secondaryLabel)
                        }
                        .foregroundStyle(selected ? LumiTheme.accentForeground : Color.primary)
                        .padding(.horizontal, 8)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(selected ? LumiTheme.accent.opacity(0.12) : LumiTheme.raised.opacity(0.65)))
                        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(selected ? LumiTheme.accent.opacity(0.55) : Color.clear, lineWidth: 1.4))
                    }
                    .buttonStyle(LumiPressStyle(scale: 0.94))
                    .accessibilityLabel(L10nFormat("界面字体：%@%@", choice.title, selected ? L10n("，已选中") : ""))
                }
            }
            Text("宋体、楷体等字体来自系统字体库；机身上没有的字体自动回退到系统字体，不会出现方框。")
                .font(LumiTheme.font(size: 12.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .lumiCard(corner: 24, padding: 18)
    }

    private let accentPresets: [(name: String, hex: String)] = [
        ("蔷薇", "#DB6382"), ("薄荷绿", "#4FBE9B"), ("海盐", "#4D86D9"),
        ("紫藤", "#8B6FD6"), ("琥珀", "#D58A2E"), ("石墨", "#6E7A89"),
        ("蜜桃", "#F08E76"), ("樱花", "#EC8EAC"), ("青柠", "#8CB84A"),
        ("天空", "#55B3D9"),
    ]

    private func presetColor(_ hex: String) -> Color {
        Color(hex: hex) ?? LumiTheme.accent
    }

    private var languageCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            sectionLabel("语言", symbol: "globe")
            Picker("界面语言", selection: Binding(
                get: { store.language },
                set: { store.setLanguage($0) }
            )) {
                ForEach(LumiLanguage.allCases) { language in
                    Text(language.title).tag(language)
                }
            }
            .pickerStyle(.segmented)
            .tint(LumiTheme.accent)
            Text("切换后立即生效，并会记住你的选择。简体中文、繁體中文与 English 覆盖界面、日期显示、弹窗与小组件。")
                .font(LumiTheme.font(size: 12.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .lumiCard(corner: 24, padding: 18)
    }

    private var privacyCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            sectionLabel("隐私与保护", symbol: "lock.shield.fill")
            NavigationLink {
                PasscodeSettingsView().environmentObject(store)
            } label: {
                HStack(spacing: 11) {
                    Image(systemName: store.passcodeEnabled ? "lock.fill" : "lock.open.fill")
                        .font(LumiTheme.font(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(store.passcodeEnabled ? LumiTheme.accent : LumiTheme.secondaryLabel.opacity(0.55)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("锁屏密码")
                            .font(LumiTheme.font(size: 14, weight: .semibold))
                        Text(store.passcodeEnabled ? L10nFormat("已开启 · %@", store.passcodeKind.shortTitle) : L10n("6 位数字或自定义密码 · 默认关闭"))
                            .font(LumiTheme.font(size: 12.5))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(LumiTheme.font(size: 12, weight: .semibold))
                        .foregroundStyle(LumiTheme.tertiaryLabel)
                }
                .foregroundStyle(.primary)
                .padding(.horizontal, 10)
                .frame(minHeight: 52)
                .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(LumiTheme.raised.opacity(0.6)))
            }
            .buttonStyle(LumiPressStyle(scale: 0.985))
            NavigationLink {
                PhotoTimelineView()
            } label: {
                toolRow(title: "照片时间轴与备注", subtitle: "真实系统相册时间轴，只保存私有备注文字", symbol: "photo.on.rectangle.angled")
            }
            .buttonStyle(LumiPressStyle(scale: 0.985))
        }
        .lumiCard(corner: 24, padding: 18)
    }

    private var widgetsCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            sectionLabel("桌面与锁屏", symbol: "rectangle.3.group.fill")
            NavigationLink {
                WidgetGuideView()
            } label: {
                toolRow(title: "小组件与实况框", subtitle: "那一天 · 日子清单 · 专注计时 · 锁屏与灵动岛", symbol: "square.grid.2x2.fill")
            }
            .buttonStyle(LumiPressStyle(scale: 0.985))
            NavigationLink {
                WidgetSelectionView()
                    .environmentObject(store)
            } label: {
                toolRow(title: "选择小组件显示的日子", subtitle: "那一天默认哪一天 · 日子清单可多选", symbol: "checklist")
            }
            .buttonStyle(LumiPressStyle(scale: 0.985))
        }
        .lumiCard(corner: 24, padding: 18)
    }

    private var feedbackCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionLabel("触感与反馈", symbol: "hand.tap.fill")
            Toggle(isOn: Binding(
                get: { store.state.settings.haptics },
                set: { _ in store.toggle(.haptics) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("触感反馈")
                        .font(LumiTheme.font(size: 14, weight: .medium))
                    Text("选择、完成、保存时，用细腻的触感回应你。")
                        .font(LumiTheme.font(size: 12.5))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
            }
            .tint(LumiTheme.accent)
            Toggle(isOn: Binding(
                get: { store.state.settings.sound },
                set: { _ in store.toggle(.sound) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("完成提示音")
                        .font(LumiTheme.font(size: 14, weight: .medium))
                    Text("专注或休息结束时，播放一段选好的提示音。")
                        .font(LumiTheme.font(size: 12.5))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
            }
            .tint(LumiTheme.accent)
            HStack(spacing: 8) {
                ForEach(LumiChimeStyle.allCases) { style in
                    let selected = (store.state.settings.chimeStyle ?? .soft) == style
                    Button {
                        store.setChimeStyle(style)
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: style.symbol)
                                .font(LumiTheme.font(size: 15, weight: .semibold))
                            Text(style.title)
                                .font(LumiTheme.font(size: 12.5, weight: .medium))
                        }
                        .foregroundStyle(selected ? Color.white : LumiTheme.secondaryLabel)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(selected ? LumiTheme.accentSolid : LumiTheme.raised.opacity(0.72)))
                    }
                    .buttonStyle(LumiPressStyle(scale: 0.94))
                    .accessibilityLabel(L10nFormat("完成铃声：%@%@", style.title, selected ? L10n("，已选中") : ""))
                }
            }
            Toggle(isOn: Binding(
                get: { store.state.settings.notifications },
                set: { _ in store.toggle(.notifications) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("消息提醒")
                        .font(LumiTheme.font(size: 14, weight: .medium))
                    Text("专注结束提醒；倒数日和纪念日在 7 / 3 / 1 天前及当天早上 9 点提醒。")
                        .font(LumiTheme.font(size: 12.5))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
            }
            .tint(LumiTheme.accent)
            Toggle(isOn: Binding(
                get: { store.dailyQuoteEnabled },
                set: { store.setDailyQuoteEnabled($0) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("每日一句")
                        .font(LumiTheme.font(size: 14, weight: .medium))
                    Text("每天早上 8:30 推送一条措辞温柔的文案，让拾光照亮今天。")
                        .font(LumiTheme.font(size: 12.5))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
            }
            .tint(LumiTheme.accent)
            .disabled(!store.state.settings.notifications)
            .opacity(store.state.settings.notifications ? 1 : 0.55)
            Toggle(isOn: Binding(
                get: { store.dailyNoteReminderEnabled },
                set: { store.setDailyNoteReminderEnabled($0) }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("每日纸条")
                        .font(LumiTheme.font(size: 14, weight: .medium))
                    Text("每天晚上 20:30 提醒你写下今天的纸条；关掉则无。")
                        .font(LumiTheme.font(size: 12.5))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
            }
            .tint(LumiTheme.accent)
            .disabled(!store.state.settings.notifications)
            .opacity(store.state.settings.notifications ? 1 : 0.55)
            if store.notificationPermissionState == .denied {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "bell.slash.fill")
                            .font(LumiTheme.font(size: 13, weight: .semibold))
                            .foregroundStyle(LumiTheme.accentForeground)
                            .padding(.top, 1)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("系统通知被关闭了")
                                .font(LumiTheme.font(size: 12.5, weight: .semibold))
                            Text("到 iPhone「设置 → 通知 → 拾光」允许通知，才能收到提醒。")
                                .font(LumiTheme.font(size: 12.5))
                                .foregroundStyle(LumiTheme.secondaryLabel)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Button {
                        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                        UIApplication.shared.open(url)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "gear")
                            Text("打开系统设置")
                        }
                        .font(LumiTheme.font(size: 12, weight: .semibold))
                        .foregroundStyle(LumiTheme.accentForeground)
                        .frame(minHeight: 44)
                        .padding(.horizontal, 12)
                        .background(Capsule().fill(LumiTheme.accent.opacity(0.12)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("打开 iPhone 设置中的拾光通知权限")
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(LumiTheme.accent.opacity(0.07)))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(LumiTheme.accent.opacity(0.22), lineWidth: 1))
            }
            Text("未完成且有截止时间的待办会在截止前 10 分钟、到点和逾期 5 分钟后提醒；逾期提醒会告诉你还有几条未办。开启 Apple 日历同步后，提前 / 到点提醒由 Apple 日历负责，拾光保留逾期汇总提醒。")
                .font(LumiTheme.font(size: 12.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
            Text("通知的铃声使用系统提醒声音；上面的铃声用于应用内完成提示。首次开启时系统会询问是否允许通知。")
                .font(LumiTheme.font(size: 12.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .lumiCard(corner: 24, padding: 18)
    }

    private var dataCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionLabel("数据与 iCloud 备份", symbol: "externaldrive.fill")
            Text("默认只保存在本机。点「导出完整数据包」，在系统分享面板选「存储到文件」→「iCloud Drive」，就能把完整备份存进你的 Apple ID 云端；换机后用「导入备份」从 iCloud Drive 取回。拾光不会索要你的 Apple ID 密码。")
                .font(LumiTheme.font(size: 12.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                guard !isExporting else { return }
                isExporting = true
                let snapshot = store.backupExportSnapshot()
                Task {
                    let url = await Task.detached(priority: .userInitiated) {
                        LumiStore.exportFileURL(state: snapshot.state, ai: snapshot.ai)
                    }.value
                    isExporting = false
                    guard let url else {
                        store.showToast("导出备份失败，请稍后再试。", symbol: "exclamationmark.triangle.fill", error: true)
                        return
                    }
                    exportShare = ExportShareItem(url: url)
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "square.and.arrow.up")
                    Text(isExporting ? L10n("正在生成备份…") : L10n("导出完整数据包"))
                    Spacer()
                    if isExporting {
                        ProgressView()
                            .controlSize(.small)
                            .tint(LumiTheme.accent)
                    } else {
                        Image(systemName: "chevron.right")
                            .font(LumiTheme.font(size: 12, weight: .semibold))
                            .foregroundStyle(LumiTheme.tertiaryLabel)
                    }
                }
                .font(LumiTheme.font(size: 14, weight: .semibold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 14)
                .frame(height: 46)
                .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(LumiTheme.raised.opacity(0.72)))
            }
            .buttonStyle(LumiPressStyle(scale: 0.985))
            Button {
                showBackupImporter = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "square.and.arrow.down")
                    Text(isReadingBackup ? L10n("正在读取备份…") : L10n("导入备份"))
                    Spacer()
                    if isReadingBackup {
                        ProgressView()
                            .controlSize(.small)
                            .tint(LumiTheme.accent)
                    } else {
                        Image(systemName: "chevron.right")
                            .font(LumiTheme.font(size: 12, weight: .semibold))
                            .foregroundStyle(LumiTheme.tertiaryLabel)
                    }
                }
                .font(LumiTheme.font(size: 14, weight: .semibold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 14)
                .frame(height: 46)
                .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(LumiTheme.raised.opacity(0.72)))
            }
            .buttonStyle(LumiPressStyle(scale: 0.985))
            // Keep the button tappable while a slow iCloud read is running:
            // a blocked read must never make the UI feel dead. A new selection
            // bumps backupReadToken and supersedes the older read.
            Button {
                if let local = LumiStore.latestLocalBackupURL() {
                    handleBackupImport(.success([local]))
                } else {
                    store.showToast("还没有 App 内备份，请先点「导出完整数据包」。", symbol: "exclamationmark.triangle.fill", error: true)
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "clock.arrow.circlepath")
                    Text("从 App 内最近备份恢复（无需选文件）")
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(LumiTheme.font(size: 12, weight: .semibold))
                        .foregroundStyle(LumiTheme.tertiaryLabel)
                }
                .font(LumiTheme.font(size: 14, weight: .semibold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 14)
                .frame(height: 46)
                .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(LumiTheme.raised.opacity(0.72)))
            }
            .buttonStyle(LumiPressStyle(scale: 0.985))
            Text("每次点「导出完整数据包」都会自动在 App 内留一份最近备份，不用再去「文件」App 找。")
                .font(LumiTheme.font(size: 12.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
            Text("备份文件导出为 .txt（UTF-8 文本，内容仍是拾光数据）。旧版 .json 备份也可以直接选。")
                .font(LumiTheme.font(size: 12.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
            Text("完整数据包包含：全部日子与日记、待办、专注记录、照片备注、设置、AI 对话，以及拾光保存在本机的照片副本。系统相册的原图不会打包；导入时如果找不到某条照片备注对应的系统照片，会自动跳过那条备注。锁屏密码、面容 ID 和 DeepSeek API Key 不包含在备份里。")
                .font(LumiTheme.font(size: 12.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
            Button(role: .destructive) {
                confirmReset = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.counterclockwise")
                    Text("重置所有数据")
                    Spacer()
                }
                .font(LumiTheme.font(size: 14, weight: .semibold))
                .foregroundStyle(Color.red)
                .padding(.horizontal, 14)
                .frame(height: 46)
                .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Color.red.opacity(0.08)))
            }
            .buttonStyle(LumiPressStyle(scale: 0.985))
        }
        .lumiCard(corner: 24, padding: 18)
    }

    private var toolsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("小工具", symbol: "wrench.and.screwdriver.fill")
            NavigationLink {
                DateCalculatorView()
            } label: {
                toolRow(title: "日期计算器", subtitle: "算一算两个日子相隔多少天", symbol: "calendar.badge.clock")
            }
            .buttonStyle(LumiPressStyle(scale: 0.985))
            NavigationLink {
                MilestonesView().environmentObject(store)
            } label: {
                toolRow(title: "里程碑", subtitle: "看看纪念日的下一个整百天", symbol: "flag.checkered")
            }
            .buttonStyle(LumiPressStyle(scale: 0.985))
            NavigationLink {
                AlbumGalleryView().environmentObject(store)
            } label: {
                toolRow(title: "倒数日相册", subtitle: "翻翻日子里留下的照片", symbol: "photo.stack")
            }
            .buttonStyle(LumiPressStyle(scale: 0.985))
            NavigationLink {
                EventLibraryView().environmentObject(store)
            } label: {
                toolRow(title: "事件库", subtitle: "从一些常见的小日子开始", symbol: "books.vertical.fill")
            }
            .buttonStyle(LumiPressStyle(scale: 0.985))
        }
        .lumiCard(corner: 24, padding: 18)
    }

    /// Optional mirror into the system Calendar. The calendar and its alerts
    /// are created only after the person turns this on and grants access.
    private var calendarCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionLabel("Apple 日历", symbol: "calendar.badge.clock")
            Toggle(isOn: Binding(
                get: { store.todoCalendarEnabled },
                set: { store.setTodoCalendarSyncEnabled($0) }
            )) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("把待办写入 Apple 日历")
                        .font(LumiTheme.font(size: 14, weight: .medium))
                    Text("有截止时间且未完成的待办会写入独立日历「拾光 Lumi · 待办」，并由 Apple 日历在提前 10 分钟和到点时提醒。完成、删除或清空截止时间后会自动移除；不会改动你的其他日程。")
                        .font(LumiTheme.font(size: 12.5))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .tint(LumiTheme.accent)
            if store.todoCalendarEnabled {
                Label("已开启 · 打开 iPhone「日历」即可看到", systemImage: "calendar.badge.checkmark")
                    .font(LumiTheme.font(size: 12.5, weight: .semibold))
                    .foregroundStyle(LumiTheme.accentForeground)
            } else {
                Text("首次开启会请求日历权限，只管理「拾光 Lumi · 待办」这一个日历。")
                    .font(LumiTheme.font(size: 12.5))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("开启后，待办的提醒由 Apple 日历负责，拾光不再重复发同一条待办的本地通知；其他日子的提醒不受影响。")
                .font(LumiTheme.font(size: 12.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .lumiCard(corner: 24, padding: 18)
    }

    private func toolRow(title: String, subtitle: String, symbol: String) -> some View {
        HStack(spacing: 11) {
            Image(systemName: symbol)
                .font(LumiTheme.font(size: 14, weight: .semibold))
                .foregroundStyle(LumiTheme.accentForeground)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(LumiTheme.accent.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                    Text(L10n(title)).font(LumiTheme.font(size: 14, weight: .semibold))
                    Text(L10n(subtitle)).font(LumiTheme.font(size: 12.5)).foregroundStyle(LumiTheme.secondaryLabel)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(LumiTheme.font(size: 12, weight: .semibold))
                .foregroundStyle(LumiTheme.tertiaryLabel)
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 50)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(LumiTheme.raised.opacity(0.55)))
    }

    private var onlineCard: some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: "globe")
                .font(LumiTheme.font(size: 15, weight: .semibold))
                .foregroundStyle(LumiTheme.accentForeground)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(LumiTheme.accent.opacity(0.12)))
            VStack(alignment: .leading, spacing: 4) {
                Text("关于联网功能")
                    .font(LumiTheme.font(size: 12, weight: .semibold))
                Text("「今日热点」默认关闭，开启后每 30 分钟从 60s API 读取微博热搜或小红书热点，并过滤明显负面词；「联网拾句」从 Hitokoto 取一句诗词；「联网校时」直接使用手机系统时间，并行向多个公共时间源快速核对偏差（约 3 秒超时），不会上传你的日子、专注记录或账号信息。")
                    .font(LumiTheme.font(size: 12.5))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle(isOn: Binding(
                    get: { store.state.settings.hotEnabled },
                    set: { store.setHotEnabled($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("今日热点（微博 / 小红书）")
                            .font(LumiTheme.font(size: 12, weight: .medium))
                        Text(L10n(store.state.settings.hotEnabled ? "已开启 · 可在今天页查看" : "默认关闭 · 需要时再开启"))
                            .font(LumiTheme.font(size: 12.5))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                    }
                }
                .tint(LumiTheme.accent)
                .padding(.top, 4)
            }
        }
        .lumiCard(corner: 24, padding: 16)
    }

    private var cloudCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionLabel("拾光云", symbol: "icloud.fill")
            NavigationLink {
                LumiCloudView()
                    .environmentObject(store)
                    .environmentObject(cloud)
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "cloud.fill")
                        .font(LumiTheme.font(size: 18, weight: .semibold))
                        .foregroundStyle(LumiTheme.accentForeground)
                        .frame(width: 40, height: 40)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(LumiTheme.accent.opacity(0.12))
                        )
                    VStack(alignment: .leading, spacing: 3) {
                        Text(cloud.isSignedIn ? L10n("拾光云已登录") : L10n("登录拾光云"))
                            .font(LumiTheme.font(size: 15, weight: .bold, design: .rounded))
                        Text(cloud.isSignedIn
                             ? (cloud.currentUser?.email ?? "")
                             : L10n("邮箱验证码登录 · 自选八类内容同步"))
                            .font(LumiTheme.font(size: 12.5))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 4)
                    if !cloud.conflicts.isEmpty {
                        Text(L10nFormat("%lld 项待确认", cloud.conflicts.count))
                            .font(LumiTheme.font(size: 12.5, weight: .bold))
                            .foregroundStyle(.orange)
                    } else if cloud.isSignedIn {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(LumiTheme.accentForeground)
                    }
                    Image(systemName: "chevron.right")
                        .font(LumiTheme.font(size: 12, weight: .bold))
                        .foregroundStyle(LumiTheme.tertiaryLabel)
                }
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("拾光云")
            Text("可选。不登录也可以继续使用，记录只留在这台设备。")
                .font(LumiTheme.font(size: 12.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .lumiCard(corner: 24, padding: 16)
    }

    private var supportCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionLabel("消息与客服", symbol: "bubble.left.and.bubble.right.fill")
            if cloud.isSignedIn {
                NavigationLink {
                    LumiSupportView()
                        .environmentObject(store)
                        .environmentObject(cloud)
                } label: {
                    supportEntry(symbol: "bubble.left.and.bubble.right.fill",
                                 title: L10n("帮助与客服"),
                                 detail: L10n("有疑问可以给拾光留言"))
                }
                .buttonStyle(.plain)
                Divider().overlay(LumiTheme.stroke)
                NavigationLink {
                    LumiNotificationsView()
                        .environmentObject(cloud)
                } label: {
                    supportEntry(symbol: "bell.fill",
                                 title: L10n("消息与通知"),
                                 detail: cloud.notificationUnreadCount > 0
                                    ? L10nFormat("有 %lld 条未读", cloud.notificationUnreadCount)
                                    : L10n("暂时没有未读消息"),
                                 badge: cloud.notificationUnreadCount)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(cloud.notificationUnreadCount > 0
                                    ? L10nFormat("消息与通知，%lld 条未读", cloud.notificationUnreadCount)
                                    : L10n("消息与通知"))
                Text("客服回复和站内通知只在登录拾光云后拉取。")
                    .font(LumiTheme.font(size: 12.5))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("登录拾光云后，可以给拾光客服留言，并在这里查看回复通知。")
                    .font(LumiTheme.font(size: 12))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
                NavigationLink {
                    LumiCloudView()
                        .environmentObject(store)
                        .environmentObject(cloud)
                } label: {
                    Label(L10n("登录拾光云"), systemImage: "icloud.fill")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(LumiSecondaryButtonStyle(fullWidth: true))
            }
        }
        .lumiCard(corner: 24, padding: 16)
    }

    private func supportEntry(symbol: String, title: String, detail: String, badge: Int = 0) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(LumiTheme.font(size: 16, weight: .semibold))
                .foregroundStyle(LumiTheme.accentForeground)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(LumiTheme.accent.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(LumiTheme.font(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(LumiTheme.font(size: 12.5))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            Spacer(minLength: 4)
            if badge > 0 {
                Text(badge > 99 ? "99+" : "\(badge)")
                    .font(LumiTheme.font(size: 12.5, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 7)
                    .frame(minHeight: 24)
                    .background(Capsule().fill(Color.red))
            }
            Image(systemName: "chevron.right")
                .font(LumiTheme.font(size: 12, weight: .bold))
                .foregroundStyle(LumiTheme.tertiaryLabel)
        }
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                BrandTile(size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text("拾光 Lumi")
                        .font(LumiTheme.font(size: 18, weight: .bold, design: .rounded))
            Text("v4.14 · 为 iOS 18 打造")
                        .font(LumiTheme.font(size: 12.5, weight: .medium))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
                Spacer()
            }
            Text("记下想见的未来，也珍惜正在发生的今天。愿你珍惜每一个值得记住的日子。")
                .font(LumiTheme.font(size: 12.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
            NavigationLink {
                LumiUpdateView()
                    .environmentObject(cloud)
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "arrow.triangle.2.circlepath")
                        .font(LumiTheme.font(size: 14, weight: .semibold))
                        .foregroundStyle(LumiTheme.accentForeground)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("版本与更新")
                            .font(LumiTheme.font(size: 14, weight: .semibold))
                        Text("检查新版本并查看更新说明")
                            .font(LumiTheme.font(size: 12.5))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                    }
                    Spacer()
                    if let update = cloud.updateInfo, update.build > cloud.updateBuildNumber {
                        Text("有新版本")
                            .font(LumiTheme.font(size: 12.5, weight: .bold))
                            .foregroundStyle(LumiTheme.accentForeground)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(LumiTheme.accent.opacity(0.12)))
                    }
                    Image(systemName: "chevron.right")
                        .font(LumiTheme.font(size: 12, weight: .bold))
                        .foregroundStyle(LumiTheme.tertiaryLabel)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("版本与更新")
            Divider().overlay(LumiTheme.stroke)
            HStack {
                Label("设计与开发", systemImage: "heart.fill")
                    .font(LumiTheme.font(size: 12.5, weight: .medium))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                Spacer()
                Text("Daniel")
                    .font(LumiTheme.font(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(LumiTheme.accentForeground)
            }
            Text("Designed & developed by Daniel.")
                .font(LumiTheme.font(size: 11, weight: .medium, design: .rounded))
                .tracking(0.4)
                .foregroundStyle(LumiTheme.tertiaryLabel)
        }
        .lumiCard(corner: 24, padding: 18)
    }

    private func sectionLabel(_ title: String, symbol: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(LumiTheme.font(size: 12, weight: .semibold))
                .foregroundStyle(LumiTheme.accentForeground)
                Text(L10n(title))
                .font(LumiTheme.font(size: 12, weight: .bold, design: .rounded))
                .tracking(0.6)
                .foregroundStyle(LumiTheme.secondaryLabel)
        }
    }
}

struct DateCalculatorView: View {
    @State private var firstDate = Date()
    @State private var secondDate = Date()

    private var dayDelta: Int {
        let calendar = LumiLogic.calendar
        let start = calendar.startOfDay(for: firstDate)
        let end = calendar.startOfDay(for: secondDate)
        return calendar.dateComponents([.day], from: start, to: end).day ?? 0
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("两个日子，隔着多少天")
                    .font(LumiTheme.font(size: 24, weight: .bold, design: .rounded))
                VStack(spacing: 12) {
                    dateRow(title: "开始的那天", date: $firstDate)
                    dateRow(title: "后来的那天", date: $secondDate)
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(dayDelta == 0 ? L10n("就是同一天") : (dayDelta > 0 ? L10nFormat("相隔 %lld 天", dayDelta) : L10nFormat("早了 %lld 天", -dayDelta)))
                        .font(LumiTheme.font(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(LumiTheme.accentForeground)
                    if dayDelta != 0 {
                        Text(L10nFormat("也就是 %lld 周 %lld 天。", abs(dayDelta) / 7, abs(dayDelta) % 7))
                            .font(LumiTheme.font(size: 13, weight: .medium))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .lumiCard(corner: 22, padding: 0)
                Button {
                    let swap = firstDate
                    firstDate = secondDate
                    secondDate = swap
                } label: {
                    Label("交换两个日期", systemImage: "arrow.left.arrow.right")
                }
                .buttonStyle(LumiPrimaryButtonStyle(fullWidth: true))
                Text("只比较日历上的日期，不包含时区或时间差。")
                    .font(LumiTheme.font(size: 12))
                    .foregroundStyle(LumiTheme.secondaryLabel)
            }
            .padding(20)
            .padding(.bottom, LumiLayout.tabContentBottomClearance)
        }
        .background(LumiTheme.background.ignoresSafeArea())
        .navigationTitle("日期计算器")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func dateRow(title: String, date: Binding<Date>) -> some View {
        HStack {
            Text(L10n(title)).font(LumiTheme.font(size: 13, weight: .medium))
            Spacer()
            DatePicker("", selection: date, displayedComponents: .date)
                .labelsHidden()
                .environment(\.locale, Locale(identifier: LumiLocalization.current.localeIdentifier))
                .accessibilityLabel(L10n(title))
        }
        .padding(14)
        .lumiCard(corner: 18, padding: 0)
    }
}

struct MilestoneRow: Identifiable {
    let id = UUID()
    let title: String
    let day: Int
    let date: Date
    let daysUntil: Int
}

struct MilestonesView: View {
    @EnvironmentObject private var store: LumiStore

    private let candidateDays = [30, 100, 200, 300, 365, 520, 1000, 1314, 2000, 3000, 5000, 10000, 13140, 20000]

    private var rows: [MilestoneRow] {
        var result: [MilestoneRow] = []
        let calendar = LumiLogic.calendar
        for event in store.state.events where event.kind == .anniversary {
            let elapsed = LumiLogic.moment(for: event, at: store.now).elapsedDays
            guard elapsed >= 0, let next = candidateDays.first(where: { $0 >= elapsed }) else { continue }
            if let date = calendar.date(byAdding: .day, value: next, to: calendar.startOfDay(for: event.date)) {
                let daysUntil = calendar.dateComponents([.day], from: calendar.startOfDay(for: store.now), to: calendar.startOfDay(for: date)).day ?? 0
                result.append(MilestoneRow(title: event.title, day: next, date: date, daysUntil: daysUntil))
            }
        }
        return result.sorted { $0.date < $1.date }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                Text("下一个值得庆祝的日子")
                    .font(LumiTheme.font(size: 22, weight: .bold, design: .rounded))
                if rows.isEmpty {
                    Text("先记下一个纪念日，里程碑会从它的起点开始帮你数。")
                        .font(LumiTheme.font(size: 14))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                        .padding(.top, 8)
                } else {
                    ForEach(rows) { row in
                        HStack(spacing: 12) {
                            VStack(spacing: 0) {
                                Text("\(row.day)").font(LumiTheme.font(size: 22, weight: .bold, design: .rounded))
                                    .foregroundStyle(LumiTheme.accentForeground)
                                Text("天").font(LumiTheme.font(size: 11.5)).foregroundStyle(LumiTheme.secondaryLabel)
                            }
                            .frame(width: 56)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(L10nFormat("「%@」第 %lld 天", row.title, row.day))
                                    .font(LumiTheme.font(size: 14, weight: .semibold))
                                Text(LumiLogic.localizedDate(row.date, style: .long))
                                    .font(LumiTheme.font(size: 12))
                                    .foregroundStyle(LumiTheme.secondaryLabel)
                            }
                            Spacer()
                            Text(row.daysUntil <= 0 ? L10n("就是今天") : L10nFormat("还有 %lld 天", row.daysUntil))
                                .font(LumiTheme.font(size: 12, weight: .semibold))
                                .foregroundStyle(row.daysUntil <= 0 ? LumiTheme.accentForeground : LumiTheme.secondaryLabel)
                        }
                        .padding(14)
                        .lumiCard(corner: 20, padding: 0)
                    }
                }
                Text("里程碑包含 30、100、365、520、1000、1314、2000、5000、10000 天等节点。")
                    .font(LumiTheme.font(size: 12))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .padding(.top, 4)
            }
            .padding(20)
            .padding(.bottom, LumiLayout.tabContentBottomClearance)
        }
        .background(LumiTheme.background.ignoresSafeArea())
        .navigationTitle("里程碑")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AlbumGalleryItem: Identifiable {
    let id: UUID
    let title: String
    let text: String
    let date: Date
    let photoAssetID: String?
    let photoFileName: String?
}

struct AlbumGalleryView: View {
    @EnvironmentObject private var store: LumiStore

    private var items: [AlbumGalleryItem] {
        var result: [AlbumGalleryItem] = []
        for event in store.state.events {
            for entry in event.entries ?? [] {
                guard entry.photoAssetID != nil || entry.photoFileName != nil else { continue }
                result.append(AlbumGalleryItem(
                    id: entry.id,
                    title: event.title,
                    text: entry.text,
                    date: entry.date,
                    photoAssetID: entry.photoAssetID,
                    photoFileName: entry.photoFileName
                ))
            }
        }
        return result.sorted { $0.date > $1.date }
    }

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("倒数日相册")
                    .font(LumiTheme.font(size: 24, weight: .bold, design: .rounded))
                if items.isEmpty {
                    Text("还没有照片。打开一个日子的编辑页，在「照片与日记」里选一张照片，它就会出现在这里。")
                        .font(LumiTheme.font(size: 13))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(items) { item in
                            VStack(alignment: .leading, spacing: 6) {
                                LumiStoredImage(
                                    assetID: item.photoAssetID,
                                    fileName: item.photoFileName,
                                    targetSize: CGSize(width: 600, height: 600)
                                ) { image in
                                    Image(uiImage: image)
                                        .resizable()
                                        .scaledToFill()
                                }
                                    .frame(height: 150)
                                    .frame(maxWidth: .infinity)
                                    .clipped()
                                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                Text(item.title)
                                    .font(LumiTheme.font(size: 13, weight: .semibold))
                                    .lineLimit(1)
                                if !item.text.isEmpty {
                                    Text(item.text)
                                        .font(LumiTheme.font(size: 12))
                                        .foregroundStyle(LumiTheme.secondaryLabel)
                                        .lineLimit(2)
                                }
                                Text(LumiLogic.localizedDateTime(item.date))
                                    .font(LumiTheme.font(size: 11))
                                    .foregroundStyle(LumiTheme.tertiaryLabel)
                            }
                            .padding(8)
                            .lumiCard(corner: 22, padding: 0)
                        }
                    }
                }
            }
            .padding(20)
            .padding(.bottom, LumiLayout.tabContentBottomClearance)
        }
        .background(LumiTheme.background.ignoresSafeArea())
        .navigationTitle("倒数日相册")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct EventLibraryTemplate: Identifiable {
    let id: String
    let title: String
    let symbol: String
    let kind: EventKind
    let offsetDays: Int
    let note: String
    let color: LumiColor
    var annual: Bool = false
}

struct EventLibraryView: View {
    @EnvironmentObject private var store: LumiStore
    @State private var filter: EventKind?
    @State private var editingEvent: DayEvent?

    private let templates: [EventLibraryTemplate] = [
        .init(id: "exam", title: "考试", symbol: "book.closed.fill", kind: .countdown, offsetDays: 30, note: "把目标写下来，然后一天一天靠近。", color: .ocean),
        .init(id: "travel", title: "旅行出发", symbol: "airplane", kind: .countdown, offsetDays: 30, note: "先把出发的日子写下来，让期待有了方向。", color: .sky),
        .init(id: "graduation", title: "毕业", symbol: "graduationcap.fill", kind: .countdown, offsetDays: 180, note: "把离开校园的那天变成可以看见的倒数。", color: .violet),
        .init(id: "new-year", title: "新年", symbol: "sparkles", kind: .countdown, offsetDays: 0, note: "把新的愿望，写进新的一年。", color: .rose, annual: true),
        .init(id: "deadline", title: "项目截止", symbol: "checklist", kind: .countdown, offsetDays: 14, note: "给重要的事留一点从容收尾的时间。", color: .sage),
        .init(id: "marathon", title: "马拉松", symbol: "figure.run", kind: .countdown, offsetDays: 60, note: "一步一步训练，也一天一天接近起点。", color: .coral),
        .init(id: "concert", title: "演唱会", symbol: "music.mic", kind: .countdown, offsetDays: 45, note: "记下那首想一起唱的歌和灯光。", color: .lavender),
        .init(id: "meeting", title: "见面日", symbol: "person.2.fill", kind: .countdown, offsetDays: 7, note: "把想见的人，放进可以等到的日历。", color: .peach),
        .init(id: "new-home", title: "搬新家", symbol: "house.fill", kind: .countdown, offsetDays: 30, note: "新地址，新生活，从写下这一天开始。", color: .gold),
        .init(id: "new-semester", title: "开学", symbol: "pencil.and.ruler.fill", kind: .countdown, offsetDays: 20, note: "新学期想学会什么？先替它留个位置。", color: .mint),
        .init(id: "holiday", title: "假期开始", symbol: "sun.max.fill", kind: .countdown, offsetDays: 30, note: "把日历翻到那一天，提前收好期待。", color: .lemon),
        .init(id: "reading", title: "读书计划", symbol: "books.vertical.fill", kind: .countdown, offsetDays: 14, note: "给自己一个温和的截止日，读几页也好。", color: .sage),
        .init(id: "my-birthday", title: "我的生日", symbol: "birthday.cake.fill", kind: .anniversary, offsetDays: 0, note: "记录来到这个世界的那一天，然后在编辑里填上真实日期。", color: .sakura),
        .init(id: "together", title: "在一起纪念日", symbol: "heart.fill", kind: .anniversary, offsetDays: 0, note: "从这一天起，我们把日子过成了「我们」。", color: .rose),
        .init(id: "wedding", title: "结婚纪念日", symbol: "heart.circle.fill", kind: .anniversary, offsetDays: 0, note: "把承诺落在一个可以年年回望的日子。", color: .coral),
        .init(id: "first-job", title: "入职纪念日", symbol: "briefcase.fill", kind: .anniversary, offsetDays: 0, note: "记住重新出发的自己，也记住一路长出的光。", color: .ocean),
        .init(id: "met", title: "认识彼此", symbol: "person.2.wave.2.fill", kind: .anniversary, offsetDays: 0, note: "遇见本身，就值得被庆祝。", color: .peach),
        .init(id: "pet", title: "第一只宠物", symbol: "pawprint.fill", kind: .anniversary, offsetDays: 0, note: "从它来到你身边的那天开始记录。", color: .gold),
        .init(id: "moved", title: "第一次搬家", symbol: "house.and.flag.fill", kind: .anniversary, offsetDays: 0, note: "记住亲手把生活安放下来的那一天。", color: .mint),
        .init(id: "first-trip", title: "第一次旅行", symbol: "airplane.circle.fill", kind: .anniversary, offsetDays: 0, note: "第一次去看世界的勇气，值得留着。", color: .sky),
        .init(id: "fitness", title: "开始运动", symbol: "figure.walk", kind: .anniversary, offsetDays: 0, note: "记录开始照顾自己的那一天。", color: .sage),
        .init(id: "early-sleep", title: "开始早睡", symbol: "moon.stars.fill", kind: .anniversary, offsetDays: 0, note: "把好好睡觉，也当作一件正经事。", color: .violet),
        .init(id: "new-skill", title: "学会一项新技能", symbol: "lightbulb.fill", kind: .anniversary, offsetDays: 0, note: "从第一次尝试的那天，慢慢成为更喜欢的自己。", color: .lavender),
    ]

    private var visibleTemplates: [EventLibraryTemplate] {
        templates.filter { filter == nil || $0.kind == filter }
    }

    private var addedCount: Int {
        templates.filter { existingEvent(for: $0) != nil }.count
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("日子灵感库")
                        .font(LumiTheme.font(size: 24, weight: .bold, design: .rounded))
                    Spacer()
                    Text(L10nFormat("已加入 %lld / %lld", addedCount, templates.count))
                        .font(LumiTheme.font(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
                Text("挑一个此刻想记下的主题。每个主题只需加入一次，之后可以从按钮或「日子」里继续填写自己的日期与故事。")
                    .font(LumiTheme.font(size: 12))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 7) {
                    libraryChip(title: "全部", selected: filter == nil) { filter = nil }
                    ForEach(EventKind.allCases) { kind in
                        libraryChip(title: kind.title, selected: filter == kind) { filter = kind }
                    }
                    Spacer(minLength: 0)
                }
                ForEach(visibleTemplates) { template in
                    let existing = existingEvent(for: template)
                    HStack(spacing: 12) {
                        Image(systemName: template.symbol)
                            .font(LumiTheme.font(size: 16, weight: .semibold))
                            .foregroundStyle(template.color.primary)
                            .frame(width: 40, height: 40)
                            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(template.color.primary.opacity(0.14)))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L10n(template.title)).font(LumiTheme.font(size: 15, weight: .semibold))
                            Text(L10n(template.note)).font(LumiTheme.font(size: 12.5)).foregroundStyle(LumiTheme.secondaryLabel).lineLimit(2)
                        }
                        Spacer(minLength: 0)
                        Button {
                            if let existing {
                                editingEvent = existing
                            } else {
                                add(template)
                            }
                        } label: {
                            Label(
                                L10n(existing == nil ? "加入" : "已加入"),
                                systemImage: existing == nil ? "plus" : "checkmark"
                            )
                            .labelStyle(.titleAndIcon)
                            .font(LumiTheme.font(size: 12, weight: .semibold))
                            .foregroundStyle(existing == nil ? Color.white : LumiTheme.accentForeground)
                            .padding(.horizontal, 11)
                            .frame(height: 34)
                            .background(Capsule().fill(existing == nil ? LumiTheme.accentSolid : LumiTheme.accent.opacity(0.10)))
                            .overlay(Capsule().strokeBorder(existing == nil ? Color.clear : LumiTheme.accent.opacity(0.22), lineWidth: 0.8))
                        }
                        .buttonStyle(LumiPressStyle(scale: 0.94))
                        .accessibilityLabel(L10nFormat("把%@加入我的日子", L10n(template.title)))
                        .accessibilityHint(existing == nil ? "" : L10n("已经加入过，点按查看或编辑"))
                    }
                    .padding(12)
                    .lumiCard(corner: 20, padding: 0)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            // This page has its own centered VStack, so the shared 132pt
            // runway lives directly inside its ScrollView content.
            .padding(.bottom, LumiLayout.tabContentBottomClearance)
        }
        .background(LumiTheme.background.ignoresSafeArea())
        .navigationTitle("事件库")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editingEvent) { event in
            EventEditorSheet(route: .edit(event))
                .environmentObject(store)
        }
    }

    private func libraryChip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(L10n(title))
                .font(LumiTheme.font(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(selected ? Color.white : LumiTheme.secondaryLabel)
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .background(Capsule().fill(selected ? LumiTheme.accentSolid : LumiTheme.raised.opacity(0.8)))
        }
        .buttonStyle(LumiPressStyle(scale: 0.95))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func existingEvent(for template: EventLibraryTemplate) -> DayEvent? {
        store.state.events.first { $0.templateID == template.id }
            ?? store.state.events.first {
                $0.kind == template.kind
                    && $0.title == L10n(template.title)
                    && $0.note == L10n(template.note)
            }
    }

    private func add(_ template: EventLibraryTemplate) {
        guard existingEvent(for: template) == nil else { return }
        let calendar = LumiLogic.calendar
        let today = calendar.startOfDay(for: Date())
        let date: Date
        switch template.kind {
        case .countdown:
            if template.annual {
                date = calendar.nextDate(
                    after: Date(),
                    matching: DateComponents(month: 1, day: 1, hour: 0, minute: 0),
                    matchingPolicy: .nextTime
                ) ?? calendar.date(byAdding: .day, value: template.offsetDays, to: today) ?? today
            } else {
                date = calendar.date(byAdding: .day, value: template.offsetDays, to: today) ?? today
            }
        case .anniversary:
            date = today
        }
        var event = DayEvent(
            title: L10n(template.title),
            kind: template.kind,
            date: date,
            color: template.color,
            note: L10n(template.note),
            category: template.kind == .anniversary ? .anniversary : .life
        )
        event.templateID = template.id
        event.annual = template.annual
        store.saveEvent(event, isNew: true)
        if store.state.settings.haptics { LumiFeedback.success(enabled: true) }
    }
}

struct ToolsListView: View {
    @EnvironmentObject private var store: LumiStore
    var showsHeading = true
    var scrollKey: String? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if showsHeading {
                    Text("小工具")
                        .font(LumiTheme.font(size: 26, weight: .bold, design: .rounded))
                }
                Text("日期计算器、里程碑、照片相册和事件库都放在这里。")
                    .font(LumiTheme.font(size: 12))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                NavigationLink { TodoListView().environmentObject(store) } label: {
                    row("待办事项", "把今天想做的小事，一件一件放下", "checklist")
                }.buttonStyle(LumiPressStyle(scale: 0.985))
                NavigationLink { SleepTrackerView().environmentObject(store) } label: {
                    row("睡眠记录", "记下入睡、起床与质量，看看睡眠趋势", "moon.stars.fill")
                }.buttonStyle(LumiPressStyle(scale: 0.985))
                NavigationLink { GradeTrackerView().environmentObject(store) } label: {
                    row("成绩记录", "用折线、柱状或表格看成绩趋势", "chart.line.uptrend.xyaxis")
                }.buttonStyle(LumiPressStyle(scale: 0.985))
                NavigationLink { PhotoTimelineView() } label: {
                    row("照片时间轴", "系统相册时间轴与私有照片备注", "photo.on.rectangle.angled")
                }.buttonStyle(LumiPressStyle(scale: 0.985))
                NavigationLink { DateCalculatorView() } label: {
                    row("日期计算器", "算一算两个日子相隔多少天", "calendar.badge.clock")
                }.buttonStyle(LumiPressStyle(scale: 0.985))
                NavigationLink { MilestonesView().environmentObject(store) } label: {
                    row("里程碑", "看看纪念日的下一个整百天", "flag.checkered")
                }.buttonStyle(LumiPressStyle(scale: 0.985))
                NavigationLink { AlbumGalleryView().environmentObject(store) } label: {
                    row("倒数日相册", "日子日记里保存的照片", "photo.stack")
                }.buttonStyle(LumiPressStyle(scale: 0.985))
                NavigationLink { EventLibraryView().environmentObject(store) } label: {
                    row("事件库", "从常见的小日子开始", "books.vertical.fill")
                }.buttonStyle(LumiPressStyle(scale: 0.985))
            }
            .padding(20)
            .padding(.bottom, LumiLayout.tabContentBottomClearance)
        }
        .lumiScrollMemory(scrollKey)
        .background(LumiTheme.background.ignoresSafeArea())
    }

    private func row(_ title: String, _ subtitle: String, _ symbol: String) -> some View {
        HStack(spacing: 11) {
            Image(systemName: symbol)
                .font(LumiTheme.font(size: 14, weight: .semibold))
                .foregroundStyle(LumiTheme.accentForeground)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(LumiTheme.accent.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n(title)).font(LumiTheme.font(size: 14, weight: .semibold))
                Text(L10n(subtitle)).font(LumiTheme.font(size: 12.5)).foregroundStyle(LumiTheme.secondaryLabel)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(LumiTheme.font(size: 12, weight: .semibold))
                .foregroundStyle(LumiTheme.tertiaryLabel)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 12)
        .frame(minHeight: 58)
        .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(LumiTheme.card))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
    }
}

struct ToolsTabView: View {
    var body: some View {
        NavigationStack {
            ToolsListView(showsHeading: false, scrollKey: "tools")
                .navigationTitle("小工具")
                .navigationBarTitleDisplayMode(.inline)
        }
        // Each pushed Tools page owns its bottom runway inside its ScrollView.
        // A safeAreaInset on this NavigationStack did not reliably propagate
        // into NavigationLink destinations (Sleep/Grades stayed behind the bar).
    }
}

struct ToolsSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ToolsListView()
                .navigationTitle("更多")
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
    }
}

struct PhotoViewerItem: Identifiable {
    let id = UUID()
    let image: UIImage
}

struct FullScreenPhotoViewer: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            ZoomablePhotoScrollView(image: image)
                .ignoresSafeArea()
            Text("双指捏合放大 · 双击也可放大")
                .font(LumiTheme.font(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.78))
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(Capsule().fill(Color.black.opacity(0.38)))
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.leading, 18)
                .padding(.top, 20)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(LumiTheme.font(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.black.opacity(0.5)))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8))
            }
            .padding(18)
            .contentShape(Circle())
            .accessibilityLabel("关闭照片")
            .accessibilityHint("回到上一页")
        }
        .statusBarHidden(true)
    }
}

/// Native photo-viewer zooming: the explicit controls and double-tap zoom
/// toward the tapped point; pinch is disabled app-wide. UIScrollView supplies
/// inertial panning for a zoomed photo.
private final class ZoomingImageScrollView: UIScrollView {
    /// Called after SwiftUI has assigned the real full-screen bounds. The
    /// initial `updateUIView` can arrive while the bounds are still zero, which
    /// previously left the zoomable image view at its intrinsic image size and
    /// made pinch / double-tap feel broken. `layoutSubviews` is guaranteed to
    /// fire once the screen-size frame exists.
    var onLayout: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }
}

struct ZoomablePhotoScrollView: UIViewRepresentable {
    let image: UIImage

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = ZoomingImageScrollView()
        scrollView.delegate = context.coordinator
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 6
        // Page/photo two-finger zoom is forbidden on every Lumi screen. Keep
        // the explicit double-tap and VoiceOver zoom actions above.
        scrollView.pinchGestureRecognizer?.isEnabled = false
        scrollView.bouncesZoom = false
        scrollView.bounces = true
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.decelerationRate = .fast
        scrollView.backgroundColor = .clear
        scrollView.isAccessibilityElement = true
        scrollView.accessibilityLabel = L10n("照片")
        scrollView.accessibilityTraits = .image
        scrollView.accessibilityValue = L10nFormat("缩放 %lld%%", 100)

        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        imageView.clipsToBounds = true
        imageView.isUserInteractionEnabled = true
        imageView.backgroundColor = .clear
        scrollView.addSubview(imageView)

        let doubleTap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        scrollView.addGestureRecognizer(doubleTap)

        context.coordinator.imageView = imageView
        context.coordinator.scrollView = scrollView
        scrollView.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: L10n("放大"), target: context.coordinator, selector: #selector(Coordinator.accessibilityZoomIn)),
            UIAccessibilityCustomAction(name: L10n("缩小"), target: context.coordinator, selector: #selector(Coordinator.accessibilityZoomOut)),
            UIAccessibilityCustomAction(name: L10n("还原"), target: context.coordinator, selector: #selector(Coordinator.accessibilityZoomReset)),
        ]
        scrollView.onLayout = { [weak scrollView, weak coordinator = context.coordinator] in
            guard let scrollView, let coordinator else { return }
            coordinator.layoutIfNeeded(scrollView)
        }
        return scrollView
    }

    func updateUIView(_ scrollView: UIScrollView, context: Context) {
        context.coordinator.imageView?.image = image
        context.coordinator.layoutIfNeeded(scrollView)
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        weak var imageView: UIImageView?
        weak var scrollView: UIScrollView?
        private var lastSize: CGSize = .zero

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

        func scrollViewDidZoom(_ scrollView: UIScrollView) {
            center(scrollView)
            scrollView.accessibilityValue = L10nFormat("缩放 %lld%%", Int((scrollView.zoomScale * 100).rounded()))
        }

        @objc func accessibilityZoomIn(_ action: UIAccessibilityCustomAction) -> Bool {
            guard let scrollView else { return false }
            scrollView.setZoomScale(min(scrollView.maximumZoomScale, max(1, scrollView.zoomScale) * 1.5), animated: true)
            return true
        }

        @objc func accessibilityZoomOut(_ action: UIAccessibilityCustomAction) -> Bool {
            guard let scrollView else { return false }
            scrollView.setZoomScale(max(1, scrollView.zoomScale / 1.5), animated: true)
            return true
        }

        @objc func accessibilityZoomReset(_ action: UIAccessibilityCustomAction) -> Bool {
            guard let scrollView else { return false }
            scrollView.setZoomScale(1, animated: true)
            return true
        }

        func layoutIfNeeded(_ scrollView: UIScrollView) {
            let size = scrollView.bounds.size
            guard size.width > 1, size.height > 1, let imageView else { return }
            if size != lastSize {
                lastSize = size
                scrollView.setZoomScale(1, animated: false)
                imageView.frame = CGRect(origin: .zero, size: size)
                scrollView.contentSize = size
                center(scrollView)
            } else if imageView.frame.size == .zero {
                imageView.frame = CGRect(origin: .zero, size: size)
                scrollView.contentSize = size
                center(scrollView)
            }
        }

        private func center(_ scrollView: UIScrollView) {
            let bounds = scrollView.bounds.size
            // During a zoom gesture the zoomed imageView is the source of
            // truth; using contentSize can lag one layout pass behind it.
            let content = imageView?.frame.size ?? scrollView.contentSize
            let horizontal = max((bounds.width - content.width) / 2, 0)
            let vertical = max((bounds.height - content.height) / 2, 0)
            scrollView.contentInset = UIEdgeInsets(top: vertical, left: horizontal, bottom: vertical, right: horizontal)
        }

        @objc func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
            guard let scrollView = recognizer.view as? UIScrollView else { return }
            if scrollView.zoomScale > 1.01 {
                scrollView.setZoomScale(1, animated: true)
                return
            }
            let point = recognizer.location(in: scrollView)
            let zoom: CGFloat = 2.6
            let width = scrollView.bounds.width / zoom
            let height = scrollView.bounds.height / zoom
            let x = min(max(point.x - width / 2, 0), max(scrollView.bounds.width - width, 0))
            let y = min(max(point.y - height / 2, 0), max(scrollView.bounds.height - height, 0))
            scrollView.zoom(to: CGRect(x: x, y: y, width: width, height: height), animated: true)
        }
    }
}

private struct ExportShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

/// The export is generated only when the user taps 导出备份. The old ShareLink
/// evaluated `exportFileURL()` from `SettingsSheet.body`, so every settings
/// body pass pretty-printed and synchronously wrote the whole app state on the
/// main thread just to construct the screen.
private struct LumiExportActivityView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
