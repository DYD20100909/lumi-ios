import SwiftUI
import PhotosUI
import UIKit

/// Opaque, content-free cover used while the app is in the app switcher or
/// while iOS shows a system sheet (Face ID, Control Centre). It is shared by
/// RootView and the Settings sheet so sheet content is hidden too.
struct LumiPrivacyCover: View {
    var body: some View {
        ZStack {
            LumiTheme.background.ignoresSafeArea()
            VStack(spacing: 12) {
                BrandTile(size: 64)
                Text("Lumi")
                    .font(LumiTheme.font(size: 18, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
            }
        }
        .accessibilityHidden(true)
    }
}

struct RootView: View {
    @EnvironmentObject private var store: LumiStore
    @EnvironmentObject private var scrollMemory: LumiScrollMemory
    @EnvironmentObject private var cloud: LumiCloudManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var hostColorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Namespace private var tabNamespace
    @State private var showSettings = false
    @State private var showWidgetPicker = false
    @State private var pendingWidgetPicker = false
    @State private var showSplash = true
    /// Opaque cover shown the moment the app stops being active, before iOS
    /// takes its app-switcher snapshot. It hides diary content behind sheets
    /// and does not rely on the passcode cover's presentation animation.
    @State private var hideForPrivacy = false
    /// A short `.inactive` (Face ID, Control Centre, app switcher) must not
    /// lock. Only a real background stay longer than the per-flow grace locks.
    @State private var backgroundedAt: Date?
    @State private var backgroundLockTask: Task<Void, Never>?
    /// Tabs are created lazily, then kept alive. Re-creating a ScrollView on
    /// every tab switch made it start at the top and jump to the remembered
    /// offset one frame later. Keeping the visited hierarchy preserves both
    /// the scroll offset and its navigation state with no visible jump.
    @State private var visitedTabs: Set<LumiTab> = [.today]
    /// Hidden tabs receive this frozen clock so they don't recompute their
    /// time-dependent leaves every second while another tab is visible.
    @StateObject private var inactiveClock = LumiClock()

    var body: some View {
        ZStack {
            LumiBackground()

            VStack(spacing: 0) {
                TopBar(showSettings: $showSettings)
                ZStack(alignment: .top) {
                    ForEach(LumiTab.allCases) { tab in
                        if tab == store.tab || visitedTabs.contains(tab) {
                            tabContent(tab)
                                .opacity(store.tab == tab ? 1 : 0)
                                .allowsHitTesting(store.tab == tab)
                                .accessibilityHidden(store.tab != tab)
                                // Keep ambient loops (the analog clock, live dot)
                                // paused behind the launch splash. They start on
                                // the same frame the splash cross-fades away, so
                                // launch does not compete with a 60 fps Canvas.
                                .environment(\.lumiTabActive, store.tab == tab && !showSplash)
                                .environmentObject(store.tab == tab ? store.clock : inactiveClock)
                                .zIndex(store.tab == tab ? 1 : 0)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
            }
            // Let every tab's content extend beneath the floating glass pill
            // down to the physical bottom edge. Content now shows through the
            // blur around the bar instead of exposing a flat dark shelf.
            .ignoresSafeArea(edges: .bottom)

            // The original floating frosted capsule, over content that now
            // reaches the bottom edge. Only the capsule has a material fill;
            // the area around it is transparent and shows the actual page.
            VStack {
                Spacer()
                FloatingTabBar(namespace: tabNamespace)
            }
            .padding(.bottom, 4)

            if let toast = store.toast {
                ToastView(toast: toast)
                    .padding(.horizontal, 20)
                    .padding(.top, 58)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    .zIndex(20)
                    .allowsHitTesting(false)
            }

            if showSplash {
                ZStack {
                    LumiTheme.background.ignoresSafeArea()
                    VStack(spacing: 14) {
                        BrandTile(size: 78)
                        Text("拾光 Lumi")
                            .font(LumiTheme.font(size: 25, weight: .bold, design: .rounded))
                            .foregroundStyle(.primary)
                        Text("把日子，过成闪闪发光的纪念。")
                            .font(LumiTheme.font(size: 13, weight: .medium))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                    }
                }
                .transition(.opacity)
                .zIndex(40)
                .accessibilityHidden(true)
            }

            if hideForPrivacy {
                LumiPrivacyCover()
                .transition(.opacity)
                .zIndex(60)
                .accessibilityHidden(true)
            }
        }
        .preferredColorScheme(store.state.settings.appearance.colorScheme)
        .tint(LumiTheme.accent)
        .environment(\.locale, Locale(identifier: store.language.localeIdentifier))
        .onChange(of: showSettings) { _, presented in
            store.setSettingsPresented(presented)
        }
        .onChange(of: showSplash) { _, showing in
            if !showing { presentWidgetPickerIfPossible() }
        }
        .onChange(of: store.isLocked) { _, locked in
            if locked {
                showSplash = false
            } else {
                // Face ID completion can arrive a beat before scenePhase
                // becomes active. Clear the privacy cover now so unlocking
                // never flashes the splash/logo on top of the restored page.
                hideForPrivacy = false
                presentWidgetPickerIfPossible()
            }
        }
        .onChange(of: store.tab) { _, next in
            if visitedTabs.contains(next) { return }
            visitedTabs.insert(next)
        }
        .onChange(of: store.state) { _, _ in
            cloud.localDidChange()
        }
        .onChange(of: store.aiMessages) { _, _ in
            cloud.localDidChange()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .inactive:
                hideForPrivacy = true
            case .background:
                hideForPrivacy = true
                scrollMemory.persistNow()
                store.flushPendingSave()
                scheduleBackgroundLock()
            case .active:
                finishBackgroundGrace()
                hideForPrivacy = false
                if store.state.settings.haptics { LumiFeedback.prepare() }
                store.refreshNotificationPermissionState()
            @unknown default:
                break
            }
        }
        .fullScreenCover(isPresented: Binding(
            get: { store.isLocked && !showSettings },
            set: { _ in }
        )) {
            PasscodeLockView()
                .environmentObject(store)
        }
        .sheet(isPresented: $showSettings) {
            SettingsSheet()
                .environmentObject(store)
                .environmentObject(cloud)
                .environment(\.colorScheme, resolvedSheetScheme)
                .preferredColorScheme(resolvedSheetScheme)
        }
        .sheet(isPresented: $showWidgetPicker) {
            NavigationStack {
                WidgetSelectionView()
                    .environmentObject(store)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            LumiToolbarAction(title: "完成", symbol: "checkmark", kind: .primary) {
                                showWidgetPicker = false
                            }
                        }
                    }
            }
            .environmentObject(store)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(32)
        }
        .alert(
            "数据恢复提示",
            isPresented: Binding(
                get: { store.recoveryNotice != nil },
                set: { if !$0 { store.recoveryNotice = nil } }
            )
        ) {
            Button("知道了") { store.recoveryNotice = nil }
        } message: {
            Text(store.recoveryNotice ?? "")
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            store.tick()
            store.rebaseEventDatesForTimeZoneChange()
            store.refreshWidgets()
            cloud.foregrounded()
        }
        .onOpenURL { url in
            handleWidgetPickerLink(url)
        }
        .task {
            cloud.start(with: store)
            if store.isLocked {
                // The lock screen is already the first screen. Do not leave
                // the launch splash queued to replay after a Face ID unlock.
                showSplash = false
            } else {
                try? await Task.sleep(nanoseconds: 280_000_000)
                withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .easeOut(duration: 0.28)) {
                    showSplash = false
                }
            }
            // Network clock verification is opt-in via the "联网校时" button;
            // launching the app no longer contacts third-party time services.
        }
    }

    @ViewBuilder private func tabContent(_ tab: LumiTab) -> some View {
        switch tab {
        case .today:
            TodayView()
        case .days:
            DaysView()
        case .timeline:
            PhotoTimelineView(asTab: true)
        case .tools:
            ToolsTabView()
        case .focus:
            FocusView()
        }
    }

    /// `.preferredColorScheme(nil)` does not clear a sheet's previously forced
    /// dark UIKit trait. Resolve “follow system” to a concrete light/dark value
    /// so the already-presented Settings sheet repaints immediately.
    private var resolvedSheetScheme: ColorScheme {
        switch store.state.settings.appearance {
        case .dark: return .dark
        case .light: return .light
        case .system: return hostColorScheme
        }
    }

    /// A widget tap can arrive while the launch splash is visible, the
    /// passcode cover is still locking the app, or Settings is already
    /// presenting a sheet. Try to present another sheet in any of those states
    /// and SwiftUI can drop the request. Keep it pending until the picker can
    /// actually come to the front.
    private func handleWidgetPickerLink(_ url: URL) {
        guard LumiDeepLink.isWidgetPicker(url) else { return }
        pendingWidgetPicker = true
        presentWidgetPickerIfPossible()
    }

    private func presentWidgetPickerIfPossible() {
        guard pendingWidgetPicker, !store.isLocked, !showSplash else { return }
        if showSettings {
            showSettings = false
            pendingWidgetPicker = true
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 420_000_000)
                presentWidgetPickerIfPossible()
            }
            return
        }
        pendingWidgetPicker = false
        if !showWidgetPicker { showWidgetPicker = true }
    }

    /// Called for a real `.background` transition, never for `.inactive`.
    /// A short app-switcher round trip or a Face ID sheet therefore keeps the
    /// current page and form alive. If the app stays in the background past
    /// the grace period, the lock flag flips there and the lock screen is
    /// already waiting when the user returns.
    private func scheduleBackgroundLock() {
        if backgroundedAt == nil { backgroundedAt = Date() }
        backgroundLockTask?.cancel()
        let grace = store.automaticLockGrace(authFlowActive: cloud.authFlowActive)
        let store = self.store
        backgroundLockTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(grace * 1_000_000_000))
            guard !Task.isCancelled else { return }
            store.lockIfNeeded()
        }
    }

    private func finishBackgroundGrace() {
        backgroundLockTask?.cancel()
        backgroundLockTask = nil
        guard let since = backgroundedAt else { return }
        backgroundedAt = nil
        let grace = store.automaticLockGrace(authFlowActive: cloud.authFlowActive)
        if Date().timeIntervalSince(since) >= grace {
            store.lockIfNeeded()
        }
    }
}

struct TopBar: View {
    @EnvironmentObject private var store: LumiStore
    @EnvironmentObject private var cloud: LumiCloudManager
    @Environment(\.colorScheme) private var hostColorScheme
    @Binding var showSettings: Bool
    @State private var showAIChat = false
    @State private var showNotifications = false

    var body: some View {
        HStack(spacing: 10) {
            BrandTile(size: 31)
            VStack(alignment: .leading, spacing: 0) {
                Text("拾光")
                    .font(LumiTheme.font(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                Text("LUMI")
                    .font(LumiTheme.font(size: 8, weight: .bold, design: .rounded))
                    .tracking(2.0)
                    .foregroundStyle(LumiTheme.secondaryLabel)
            }
            Spacer(minLength: 6)

            if store.state.timer.running {
                TopBarTimerBadge()
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
            }

            Button {
                if store.state.settings.haptics { LumiFeedback.tap() }
                showAIChat = true
            } label: {
                Image(systemName: "sparkles")
                    .font(LumiTheme.font(size: 15, weight: .semibold))
                    .foregroundStyle(LumiTheme.accentForeground)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(LumiTheme.card.opacity(0.86)))
                    .overlay(Circle().strokeBorder(LumiTheme.accent.opacity(0.24), lineWidth: 0.8))
            }
            .buttonStyle(LumiPressStyle(scale: 0.9))
            .accessibilityLabel("打开小光 AI 聊天")

            if cloud.isSignedIn {
                Button {
                    if store.state.settings.haptics { LumiFeedback.tap() }
                    showNotifications = true
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "bell")
                            .font(LumiTheme.font(size: 15, weight: .semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(LumiTheme.card.opacity(0.86)))
                            .overlay(Circle().strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
                        if cloud.notificationUnreadCount > 0 {
                            Text(cloud.notificationUnreadCount > 99 ? "99+" : "\(cloud.notificationUnreadCount)")
                                .font(LumiTheme.font(size: 9.5, weight: .bold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .frame(minHeight: 18)
                                .background(Capsule().fill(Color.red))
                                .offset(x: 9, y: -5)
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(width: 44, height: 44)
                }
                .buttonStyle(LumiPressStyle(scale: 0.9))
                .accessibilityLabel(cloud.notificationUnreadCount > 0
                                    ? L10nFormat("消息，%lld 条未读", cloud.notificationUnreadCount)
                                    : L10n("消息"))
            }

            Menu {
                ForEach(LumiAppearance.allCases) { appearance in
                    Button {
                        store.setAppearance(appearance)
                    } label: {
                        if store.state.settings.appearance == appearance {
                            Label(appearance.title, systemImage: "checkmark")
                        } else {
                            Label(appearance.title, systemImage: appearance.symbol)
                        }
                    }
                }
            } label: {
                Image(systemName: store.state.settings.appearance.symbol)
                    .font(LumiTheme.font(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(LumiTheme.card.opacity(0.86)))
                    .overlay(Circle().strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
            }
            .buttonStyle(LumiPressStyle(scale: 0.9))
            .accessibilityLabel(L10nFormat("外观：%@", store.state.settings.appearance.title))

            Button {
                if store.state.settings.haptics { LumiFeedback.tap() }
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(LumiTheme.font(size: 16, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(LumiTheme.card.opacity(0.86)))
                    .overlay(Circle().strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
            }
            .buttonStyle(LumiPressStyle(scale: 0.9))
            .accessibilityLabel("设置")
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .sheet(isPresented: $showAIChat) {
            AIChatSheet()
                .environmentObject(store)
                .environment(\.colorScheme, resolvedTopScheme)
                .preferredColorScheme(resolvedTopScheme)
        }
        .sheet(isPresented: $showNotifications) {
            NavigationStack {
                LumiNotificationsView()
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            LumiToolbarAction(title: "关闭", symbol: "xmark", kind: .neutral) {
                                showNotifications = false
                            }
                        }
                    }
            }
            .environmentObject(store)
            .environmentObject(cloud)
        }
    }

    private var resolvedTopScheme: ColorScheme {
        switch store.state.settings.appearance {
        case .dark: return .dark
        case .light: return .light
        case .system: return hostColorScheme
        }
    }
}

/// Isolates the once-per-second clock subscription to the tiny timer badge.
/// TopBar itself no longer re-evaluates every second while no focus timer is
/// running, which keeps button hit-testing and the top navigation stable.
private struct TopBarTimerBadge: View {
    @EnvironmentObject private var store: LumiStore
    @EnvironmentObject private var clock: LumiClock

    var body: some View {
        let color = store.state.timer.mode.colors[0]
        Button {
            store.select(.focus)
        } label: {
            HStack(spacing: 5) {
                LiveDot(color: color)
                Text(LumiLogic.clockString(store.currentRemaining(at: clock.now)))
                    .font(LumiTheme.font(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
            .foregroundStyle(color)
            .padding(.horizontal, 10)
            .frame(height: 36)
            .background(Capsule().fill(color.opacity(0.12)))
            .overlay(Capsule().strokeBorder(color.opacity(0.20), lineWidth: 0.8))
        }
        .buttonStyle(LumiPressStyle())
        .accessibilityLabel("计时进行中，点击回到专注")
    }
}

struct FloatingTabBar: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var namespace: Namespace.ID

    var body: some View {
        HStack(spacing: 2) {
            ForEach(LumiTab.allCases) { tab in
                Button {
                    store.select(tab)
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.symbol)
                            .font(LumiTheme.font(size: 18, weight: .semibold))
                        Text(tab.title)
                            .font(LumiTheme.font(size: 10, weight: .semibold, design: .rounded))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .foregroundStyle(store.tab == tab ? LumiTheme.accentForeground : LumiTheme.secondaryLabel)
                    .background {
                        if store.tab == tab {
                            RoundedRectangle(cornerRadius: 21, style: .continuous)
                                .fill(LumiTheme.accent.opacity(0.12))
                                .matchedGeometryEffect(id: "selectedTab", in: namespace)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(LumiPressStyle(scale: 0.94))
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(store.tab == tab ? .isSelected : [])
            }
        }
        .padding(6)
        .animation(reduceMotion ? nil : LumiMotion.tab, value: store.tab)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.8)
        )
        .padding(.horizontal, 18)
    }
}

struct ToastView: View {
    let toast: ToastMessage

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: toast.isError ? "exclamationmark.triangle.fill" : toast.symbol)
                .font(LumiTheme.font(size: 14, weight: .semibold))
            Text(toast.text)
                .font(LumiTheme.font(size: 13, weight: .medium))
                .multilineTextAlignment(.leading)
                .lineLimit(3)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .background(Capsule(style: .continuous).fill(toast.isError ? Color(red: 0.82, green: 0.25, blue: 0.27).opacity(0.96) : Color.black.opacity(0.86)))
        .shadow(color: .black.opacity(0.24), radius: 18, y: 7)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
    }
}

private let lumiAIPhotoLimit = 6

private struct PendingAIPhoto: Identifiable {
    let id: String
    let image: UIImage
    let summary: String
}

struct AIChatSheet: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var keyDraft = ""
    @State private var showKeyEditor = false
    @StateObject private var speech = LumiSpeechRecognizer()
    @State private var pickedPhotos: [PhotosPickerItem] = []
    @State private var pendingPhotos: [PendingAIPhoto] = []
    @State private var isAnalyzingPhotos = false
    @State private var photoError: String?
    @State private var photoTask: Task<Void, Never>?
    @State private var speechBase = ""
    @FocusState private var inputFocused: Bool
    @AccessibilityFocusState private var approvalFocus: Bool
    @State private var sendTask: Task<Void, Never>?
    @State private var showClearConfirm = false
    @AppStorage("LumiAIDataConsentV1") private var aiDataConsent = false
    @State private var showDataScope = false
    @State private var pendingSendText: String?
    @State private var pendingSendImages: [UIImage] = []
    @State private var pendingSendSummaries: [String] = []
    @State private var pendingSendClearComposer = false
    @State private var draftNotice: String?
    @State private var speechDraftActive = false
    private let initialDraft: String

    init(initialDraft: String = "") {
        self.initialDraft = initialDraft
        _draft = State(initialValue: initialDraft)
    }

    private var suggestions: [String] {
        if store.aiMode == .local {
            return [
                "最近有什么值得期待的日子？",
                "我今天还有什么待办？",
                "今天专注了多久？",
                "这个 App 怎么用？",
            ]
        }
        return [
            "帮我创建 12 月 31 日的跨年倒数日",
            "帮我加一件明天要交的待办",
            "把专注时长改成 30 分钟，并开启自动开始下一段",
            "把首页今日纸条换成：慢慢来，一切都在变好",
            "帮我记一条成绩：数学期中 95 分，满分 100 分",
        ]
    }

    var body: some View {
        NavigationStack {
            Group {
                if showKeyEditor {
                    keySetup
                } else {
                    chatArea
                }
            }
            .background(LumiTheme.background.ignoresSafeArea())
            .navigationTitle("小光 · AI")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    LumiToolbarAction(title: "关闭", symbol: "xmark", kind: .neutral) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    LumiToolbarAction(
                        title: showKeyEditor ? "返回" : "Key",
                        symbol: showKeyEditor ? "arrow.uturn.backward" : "key.fill",
                        kind: .primary
                    ) {
                        if showKeyEditor, !store.aiKeyConfigured, store.aiMode == .deepSeek {
                            store.setAIMode(.local)
                        }
                        withAnimation(LumiMotion.quick) { showKeyEditor.toggle() }
                    }
                }
            }
        }
        .accessibilityHidden(store.aiPendingApproval != nil)
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(32)
        .overlay {
            if let request = store.aiPendingApproval {
                ZStack(alignment: .bottom) {
                    Color.black.opacity(0.34)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture { }
                    AIApprovalCard(
                        request: request,
                        onConfirm: {
                            store.resolveAIPendingApproval(true)
                            approvalFocus = false
                            inputFocused = true
                        },
                        onCancel: {
                            store.resolveAIPendingApproval(false)
                            approvalFocus = false
                            inputFocused = true
                        }
                    )
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                    .accessibilityElement(children: .contain)
                    .accessibilityAddTraits(.isModal)
                    .accessibilityFocused($approvalFocus)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                .transition(.opacity)
                .accessibilityAddTraits(.isModal)
            }
        }
        .animation(LumiMotion.modal, value: store.aiPendingApproval?.id)
        .confirmationDialog(
            "清空全部聊天记录？",
            isPresented: $showClearConfirm,
            titleVisibility: .visible
        ) {
            Button("清空全部对话", role: .destructive) {
                store.clearAIHistory()
            }
            Button("取消", role: .cancel) { }
        } message: {
            Text("这会删除所有聊天消息，无法恢复。你的日子、日记与照片备注不会受影响。")
        }
        .sheet(isPresented: $showDataScope, onDismiss: {
            pendingSendText = nil
            pendingSendImages = []
            pendingSendSummaries = []
            pendingSendClearComposer = false
        }) {
            AIDataScopeSheet(
                isForSending: pendingSendText != nil,
                imageCount: pendingSendImages.count
            ) {
                let isSending = pendingSendText != nil
                let text = pendingSendText
                let images = pendingSendImages
                let summaries = pendingSendSummaries
                let clearComposer = pendingSendClearComposer
                pendingSendText = nil
                pendingSendImages = []
                pendingSendSummaries = []
                pendingSendClearComposer = false
                showDataScope = false
                if isSending { aiDataConsent = true }
                if let text {
                    beginSend(text: text, images: images, summaries: summaries, clearComposer: clearComposer)
                }
            } onDecline: {
                let droppedPhoto = !pendingSendImages.isEmpty
                store.setAIMode(.local)
                pendingSendText = nil
                pendingSendImages = []
                pendingSendSummaries = []
                pendingSendClearComposer = false
                showDataScope = false
                store.showToast(
                    droppedPhoto
                        ? "已切回本机小光，不会上传。照片没有发送，文字已保留。"
                        : "已切回本机小光，不会上传。",
                    symbol: "iphone.gen3"
                )
            }
            .environmentObject(store)
        }
        .onChange(of: store.aiPendingApproval?.id) { _, newValue in
            if newValue != nil {
                inputFocused = false
                if speech.isRecording { speech.stop() }
                approvalFocus = true
                if let request = store.aiPendingApproval {
                    UIAccessibility.post(notification: .screenChanged, argument: request.title)
                }
            } else {
                approvalFocus = false
            }
        }
        .onDisappear {
            sendTask?.cancel()
            photoTask?.cancel()
            if speech.isRecording || speech.isStarting {
                speech.stop()
            }
            if store.aiMode == .deepSeek, !store.aiKeyConfigured {
                store.setAIMode(.local)
            }
            store.cancelAIPendingApproval()
        }
    }

    private var keySetup: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles")
                        .font(LumiTheme.font(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(LumiTheme.accentSolid))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("小光 · 拾光智能助手")
                            .font(LumiTheme.font(size: 20, weight: .bold, design: .rounded))
                Text("本机模式不需要 Key，也不上传；填入 Key 后可额外使用 DeepSeek 生成文案、识别图片，并在确认后修改数据。")
                            .font(LumiTheme.font(size: 12))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                    }
                }
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 7) {
                        Image(systemName: "checkmark.shield.fill")
                            .font(LumiTheme.font(size: 13, weight: .semibold))
                            .foregroundStyle(LumiTheme.accentForeground)
                        Text("小光已获得的权限")
                            .font(LumiTheme.font(size: 12.5, weight: .semibold, design: .rounded))
                    }
                    aiPermissionRow(symbol: "eye.fill", text: "读取：日子、日记、照片备注、待办、专注统计、计时器、设置与小组件选择")
                    aiPermissionRow(symbol: "pencil.and.outline", text: "修改：新增、修改、删除，每次都需要你在确认卡片上点确认")
                    aiPermissionRow(symbol: "lock.fill", text: "不开放：锁屏密码、面容 ID、DeepSeek API Key")
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(LumiTheme.card))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
                Text("DeepSeek 模式需要你自己的 API Key；它只保存在这台 iPhone 的钥匙串里，不会写入日子数据或聊天记录。不填 Key 也可以返回使用本机模式，本机模式不会发出任何网络请求。")
                    .font(LumiTheme.font(size: 12.5))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
                SecureField("粘贴 DeepSeek API Key（sk-…）", text: $keyDraft)
                    .font(LumiTheme.font(size: 14))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 14)
                    .frame(height: 48)
                    .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(LumiTheme.card))
                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
                if let error = store.aiError {
                    Label(L10n(error), systemImage: "exclamationmark.circle.fill")
                        .font(LumiTheme.font(size: 12, weight: .medium))
                        .foregroundStyle(Color.red)
                }
                Button {
                    let value = keyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !value.isEmpty else {
                        store.aiError = "先粘贴一个 DeepSeek API Key。"
                        return
                    }
                    store.saveAPIKey(value)
                    keyDraft = ""
                    showKeyEditor = false
                    inputFocused = true
                } label: {
                    Label("保存 Key 并开始聊天", systemImage: "checkmark.seal.fill")
                }
                .buttonStyle(LumiPrimaryButtonStyle(fullWidth: true))
                if store.aiKeyConfigured {
                    Button(role: .destructive) {
                        store.clearAPIKey()
                        keyDraft = ""
                    } label: {
                        Label("清除已保存的 Key", systemImage: "key.slash")
                    }
                    .font(LumiTheme.font(size: 13, weight: .medium))
                }
                Link(destination: URL(string: "https://platform.deepseek.com/api_keys")!) {
                    Label("去 DeepSeek 开放平台创建 API Key", systemImage: "arrow.up.right.square")
                        .font(LumiTheme.font(size: 13, weight: .semibold))
                        .foregroundStyle(LumiTheme.accentForeground)
                }
            Text("只有你主动发送消息或照片时，小光才会读取你的拾光数据。本地模式完全在本机回答，不上传，也不会修改数据；DeepSeek 模式会把文字摘要、对话，以及你主动附上的照片发给 DeepSeek；保存 Key 或点刷新余额时，会用 API Key 读取账户余额，不附带任何记录。所有新增、修改、删除都会先显示由本机生成的确认卡片，只有你点确认才会执行。照片先在 iPhone 本地缩小并用 Vision 提取场景与文字；发送时压缩图会上传，供小光直接查看截图中的文字和数据。锁屏密码、面容 ID 与 API Key 不对小光开放。AI 仍可能出错，请在确认前看清内容。")
                    .font(LumiTheme.font(size: 10.5))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func aiPermissionRow(symbol: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: symbol)
                .font(LumiTheme.font(size: 10.5, weight: .semibold))
                .foregroundStyle(LumiTheme.accentForeground)
                .frame(width: 16, height: 17)
            Text(L10n(text))
                .font(LumiTheme.font(size: 11.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var aiPermissionHeader: some View {
        HStack(spacing: 10) {
            Image(systemName: "checkmark.shield.fill")
                .font(LumiTheme.font(size: 15, weight: .semibold))
                .foregroundStyle(LumiTheme.accentForeground)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(LumiTheme.accent.opacity(0.12)))
            VStack(alignment: .leading, spacing: 1) {
                Text("已授权读取全部数据")
                    .font(LumiTheme.font(size: 12, weight: .semibold, design: .rounded))
                Text("任何修改都会先请你确认")
                    .font(LumiTheme.font(size: 10.5, weight: .medium))
                    .foregroundStyle(LumiTheme.secondaryLabel)
            }
            Spacer(minLength: 4)
            if store.aiMode == .deepSeek {
                LumiToolbarAction(title: "范围", symbol: "slider.horizontal.3", kind: .neutral) {
                    showDataScope = true
                }
                .accessibilityLabel("查看将发送给 DeepSeek 的数据")
            }
            LumiToolbarAction(title: "清空", symbol: "trash", kind: .neutral) {
                showClearConfirm = true
            }
            .disabled(store.isAISending || store.aiMessages.isEmpty)
            .opacity(store.isAISending || store.aiMessages.isEmpty ? 0.45 : 1)
            .accessibilityLabel("清空全部聊天记录")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
        .overlay(alignment: .bottom) {
            Rectangle().fill(LumiTheme.stroke).frame(height: 0.5)
        }
    }

    private var modeBar: some View {
        VStack(spacing: 5) {
            HStack(spacing: 4) {
                ForEach([LumiAIEngine.local, .deepSeek], id: \.self) { engine in
                    let selected = store.aiMode == engine
                    Button {
                        if store.state.settings.haptics { LumiFeedback.selection() }
                        if engine == .deepSeek && !store.aiKeyConfigured {
                            store.setAIMode(.deepSeek)
                            showKeyEditor = true
                        } else {
                            store.setAIMode(engine)
                        }
                    } label: {
                        Label(
                            L10n(engine == .local ? "本机" : "DeepSeek"),
                            systemImage: engine == .local ? "iphone.gen3" : "cloud.fill"
                        )
                        .font(LumiTheme.font(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(selected ? Color.white : LumiTheme.secondaryLabel)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(Capsule().fill(selected ? LumiTheme.accentSolid : Color.clear))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(4)
            .background(Capsule().fill(LumiTheme.raised.opacity(0.8)))
            Text(L10n(store.aiMode == .local
                 ? "不上传 · 只读本机数据问答"
                 : "联网发送文字 · 修改前由你确认"))
                .font(LumiTheme.font(size: 10, weight: .medium))
                .foregroundStyle(LumiTheme.secondaryLabel)
            if store.aiMode == .deepSeek, store.aiKeyConfigured {
                HStack(spacing: 7) {
                    Image(systemName: "creditcard")
                        .font(LumiTheme.font(size: 11, weight: .semibold))
                        .foregroundStyle(LumiTheme.accentForeground)
                    Text(L10n("DeepSeek 余额"))
                        .font(LumiTheme.font(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                    if store.aiBalanceLoading {
                        ProgressView().controlSize(.mini)
                        Text(L10n("查询中…"))
                            .font(LumiTheme.font(size: 11))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                    } else if let summary = store.aiBalanceSummary {
                        Text(summary)
                            .font(LumiTheme.font(size: 11.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                    } else if store.aiBalanceError != nil {
                        Text(L10n("查询失败，点刷新重试"))
                            .font(LumiTheme.font(size: 11, weight: .medium))
                            .foregroundStyle(Color.red)
                    } else {
                        Text(L10n("点刷新查询"))
                            .font(LumiTheme.font(size: 11))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                    }
                    Spacer(minLength: 4)
                    Button {
                        if store.state.settings.haptics { LumiFeedback.selection() }
                        store.refreshAIBalance(force: true)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(LumiTheme.font(size: 11.5, weight: .semibold))
                            .foregroundStyle(LumiTheme.accentForeground)
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(LumiPressStyle(scale: 0.9))
                    .disabled(store.aiBalanceLoading)
                    .accessibilityLabel(L10n("刷新 DeepSeek 余额"))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(LumiTheme.card))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(LumiTheme.background.opacity(0.96))
    }

    private var chatArea: some View {
        VStack(spacing: 0) {
            aiPermissionHeader
            modeBar
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if store.aiMessages.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(L10n(store.aiMode == .local ? "本地小光，能帮你看什么？" : "今天想让小光帮你做什么？"))
                                    .font(LumiTheme.font(size: 22, weight: .bold, design: .rounded))
                                Text(L10n(store.aiMode == .local
                                     ? "本地模式会读取此刻的拾光数据，直接回答日子、待办、专注、照片备注和 App 用法。不上传，也不会修改数据。"
                                     : "DeepSeek 模式能读取你的全部拾光数据，也能在得到你确认后新增、修改或删除内容。下面这些可以先试试："))
                                    .font(LumiTheme.font(size: 12))
                                    .foregroundStyle(LumiTheme.secondaryLabel)
                                ForEach(suggestions, id: \.self) { suggestion in
                                    Button {
                                        send(suggestion, includeAttachment: false)
                                    } label: {
                                        HStack(spacing: 8) {
                                            Image(systemName: "sparkles")
                                                .foregroundStyle(LumiTheme.accentForeground)
                                            Text(L10n(suggestion))
                                                .font(LumiTheme.font(size: 13, weight: .medium))
                                                .multilineTextAlignment(.leading)
                                            Spacer(minLength: 0)
                                        }
                                        .foregroundStyle(.primary)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 11)
                                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(LumiTheme.card))
                                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
                                    }
                                    .buttonStyle(LumiPressStyle(scale: 0.98))
                                }
                            }
                            .padding(.top, 12)
                        }
                        ForEach(store.aiMessages) { message in
                            AIBubble(message: message)
                        }
                        if store.isAISending {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.mini).tint(LumiTheme.accent)
                                Text(L10n(store.aiMode == .local ? "正在查看本机数据…" : "小光正在想…"))
                                    .font(LumiTheme.font(size: 12))
                                    .foregroundStyle(LumiTheme.secondaryLabel)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(LumiTheme.card))
                        }
                        if let error = store.aiError {
                            Label(L10n(error), systemImage: "exclamationmark.circle.fill")
                                .font(LumiTheme.font(size: 12, weight: .medium))
                                .foregroundStyle(Color.red)
                                .padding(.vertical, 4)
                        }
                        Color.clear.frame(height: 1).id("ai-bottom")
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 16)
                }
                .scrollDismissesKeyboard(.interactively)
                .onAppear {
                    // Opening an existing conversation used to land on the
                    // oldest bubbles because nothing scrolled on first
                    // appearance. Jump to the newest message once layout is
                    // ready (retry once after the sheet presentation settles).
                    guard !store.aiMessages.isEmpty else { return }
                    DispatchQueue.main.async {
                        proxy.scrollTo("ai-bottom", anchor: .bottom)
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        proxy.scrollTo("ai-bottom", anchor: .bottom)
                    }
                }
                .onChange(of: store.aiMessages.count) { _, _ in
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("ai-bottom", anchor: .bottom) }
                }
                .onChange(of: store.aiMessages.last?.id) { _, _ in
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("ai-bottom", anchor: .bottom) }
                }
                .onChange(of: store.isAISending) { _, sending in
                    if sending { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("ai-bottom", anchor: .bottom) } }
                }
            }

            VStack(spacing: 8) {
                if isAnalyzingPhotos {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.mini).tint(LumiTheme.accent)
                        Text("小光正在本地准备照片…")
                            .font(LumiTheme.font(size: 11.5, weight: .medium))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16)
                }
                if !pendingPhotos.isEmpty {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 6) {
                            Image(systemName: "photo.fill")
                                .font(LumiTheme.font(size: 11, weight: .semibold))
                                .foregroundStyle(LumiTheme.accentForeground)
                            Text(L10nFormat("已附 %lld 张", pendingPhotos.count))
                                .font(LumiTheme.font(size: 11.5, weight: .semibold))
                                .foregroundStyle(LumiTheme.accentForeground)
                            Spacer(minLength: 4)
                            Text(L10nFormat("最多 %lld 张", lumiAIPhotoLimit))
                                .font(LumiTheme.font(size: 10))
                                .foregroundStyle(LumiTheme.secondaryLabel)
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(Array(pendingPhotos.enumerated()), id: \.element.id) { index, photo in
                                    ZStack(alignment: .topTrailing) {
                                        Image(uiImage: photo.image)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 62, height: 62)
                                            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                                    .strokeBorder(LumiTheme.stroke, lineWidth: 0.8)
                                            )
                                        Button {
                                            pendingPhotos.removeAll { $0.id == photo.id }
                                            photoError = nil
                                        } label: {
                                            Image(systemName: "xmark.circle.fill")
                                                .font(LumiTheme.font(size: 19, weight: .semibold))
                                                .foregroundStyle(Color.white, LumiTheme.accentSolid.opacity(0.95))
                                                .frame(width: 30, height: 30)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(LumiPressStyle(scale: 0.9))
                                        .disabled(isAnalyzingPhotos || store.isAISending)
                                        .accessibilityLabel(L10nFormat("移除第 %lld 张照片", index + 1))
                                        .offset(x: 5, y: -5)
                                    }
                                }
                            }
                            .padding(.vertical, 5)
                            .padding(.trailing, 4)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 17, style: .continuous).fill(LumiTheme.card))
                    .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
                    .padding(.horizontal, 14)
                }
                if let photoError {
                    Text(L10n(photoError))
                        .font(LumiTheme.font(size: 11, weight: .medium))
                        .foregroundStyle(Color.red)
                        .padding(.horizontal, 16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let speechError = speech.errorMessage {
                    Text(L10n(speechError))
                        .font(LumiTheme.font(size: 11, weight: .medium))
                        .foregroundStyle(Color.red)
                        .padding(.horizontal, 16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if draftNotice != nil || draft.count > 3500 {
                    HStack(spacing: 8) {
                        if let draftNotice {
                            Text(L10n(draftNotice))
                                .font(LumiTheme.font(size: 10.5, weight: .medium))
                                .foregroundStyle(Color.red)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Text("\(draft.count)/4000")
                            .font(LumiTheme.font(size: 10))
                            .foregroundStyle(draft.count >= 4000 ? Color.red : LumiTheme.secondaryLabel)
                            .monospacedDigit()
                    }
                    .padding(.horizontal, 16)
                }
                HStack(alignment: .bottom, spacing: 7) {
                    PhotosPicker(
                        selection: $pickedPhotos,
                        maxSelectionCount: lumiAIPhotoLimit,
                        matching: .images,
                        photoLibrary: .shared()
                    ) {
                        Image(systemName: "photo.on.rectangle")
                            .font(LumiTheme.font(size: 15, weight: .semibold))
                            .foregroundStyle(LumiTheme.accentForeground)
                            .frame(width: 36, height: 38)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(LumiTheme.card))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
                            .overlay(alignment: .topTrailing) {
                                if !pendingPhotos.isEmpty {
                                    Text("\(pendingPhotos.count)")
                                        .font(.system(size: 9, weight: .bold, design: .rounded))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 4)
                                        .frame(minWidth: 16, minHeight: 16)
                                        .background(Capsule().fill(LumiTheme.accentSolid))
                                        .offset(x: 5, y: -5)
                                        .accessibilityHidden(true)
                                }
                            }
                    }
                    .buttonStyle(LumiPressStyle(scale: 0.9))
                    .disabled(isAnalyzingPhotos || store.isAISending)
                    .accessibilityLabel(Text(L10nFormat("选择照片发给小光（最多 %lld 张）", lumiAIPhotoLimit)))

                    TextField("和小光说点什么，或按麦克风…", text: $draft, axis: .vertical)
                        .font(LumiTheme.font(size: 14))
                        .lineLimit(1...4)
                        .focused($inputFocused)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(LumiTheme.card))
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))

                    Button {
                        toggleSpeech()
                    } label: {
                        Image(systemName: speech.isRecording ? "waveform.circle.fill" : "mic.fill")
                            .font(LumiTheme.font(size: 15, weight: .semibold))
                            .foregroundStyle(speech.isRecording ? Color.white : LumiTheme.accentForeground)
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(speech.isRecording ? LumiTheme.accent : LumiTheme.card))
                            .overlay(Circle().strokeBorder(speech.isRecording ? Color.clear : LumiTheme.stroke, lineWidth: 0.8))
                            .symbolEffect(.pulse, isActive: speech.isRecording)
                    }
                    .buttonStyle(LumiPressStyle(scale: 0.9))
                    .disabled(speech.isStarting)
                    .opacity(speech.isStarting ? 0.55 : 1)
                    .accessibilityLabel(speech.isStarting ? "正在准备麦克风…" : (speech.isRecording ? "停止语音输入" : "开始语音输入"))

                    Button {
                        if store.isAISending {
                            cancelSending()
                        } else {
                            send(draft)
                        }
                    } label: {
                        Image(systemName: store.isAISending ? "stop.fill" : "arrow.up")
                            .font(LumiTheme.font(size: 15, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(LumiTheme.accentSolid.opacity(store.isAISending || !sendDisabled ? 1 : 0.35)))
                    }
                    .buttonStyle(LumiPressStyle(scale: 0.9))
                    .disabled(store.isAISending ? false : sendDisabled)
                    .accessibilityLabel(store.isAISending ? "停止本次回复" : "发送消息")
                }
                .padding(.horizontal, 12)
            }
            .padding(.top, 8)
            .padding(.bottom, 8)
            .background(.ultraThinMaterial)
            .onChange(of: pickedPhotos) { _, items in
                guard !items.isEmpty else { return }
                photoTask?.cancel()
                photoTask = Task { await addPickedPhotos(items) }
            }
            .onChange(of: speech.transcript) { _, value in
                // Only an active dictation session may write to the composer.
                // Late recognition callbacks after Send must not refill it.
                guard speechDraftActive else { return }
                draft = speechBase.isEmpty ? value : speechBase + value
            }
            .onChange(of: draft) { _, value in
                if value.count > 4000 {
                    draft = String(value.prefix(4000))
                    draftNotice = "消息最多 4000 字，已保留前 4000 字（尚未发送）。"
                } else if draftNotice != nil, value.count < 3900 {
                    draftNotice = nil
                }
            }
        }
    }

    private var sendDisabled: Bool {
        let emptyText = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return (emptyText && pendingPhotos.isEmpty) || store.isAISending || isAnalyzingPhotos
    }

    private func send(_ raw: String, includeAttachment: Bool = true) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let images = includeAttachment ? pendingPhotos.map(\.image) : []
        let summaries = includeAttachment ? pendingPhotos.map(\.summary) : []
        guard (!text.isEmpty || !images.isEmpty), !store.isAISending, !isAnalyzingPhotos else { return }
        guard text.count <= 4000 else {
            draftNotice = "消息最多 4000 字，请缩短后再发送。"
            return
        }
        stopDictationForSend()
        if store.aiMode == .deepSeek, !aiDataConsent {
            // The first network request must not happen until the person has
            // seen the category switches and the context preview.
            pendingSendText = text
            pendingSendImages = images
            pendingSendSummaries = summaries
            pendingSendClearComposer = raw == draft
            showDataScope = true
            return
        }
        beginSend(text: text, images: images, summaries: summaries, clearComposer: true)
    }

    private func beginSend(text: String, images: [UIImage], summaries: [String]? = nil, clearComposer: Bool) {
        stopDictationForSend()
        if clearComposer {
            draft = ""
            pendingPhotos = []
            pickedPhotos = []
            photoError = nil
            photoTask?.cancel()
            photoTask = nil
        }
        draftNotice = nil
        inputFocused = false
        sendTask?.cancel()
        sendTask = Task {
            await store.sendAIMessage(text, attachmentImages: images, attachmentSummaries: summaries)
        }
    }

    /// Sending a message ends dictation immediately. Otherwise the recorder
    /// keeps listening, and a late partial/final transcript arrives after the
    /// composer was cleared and writes the just-sent text back into it.
    private func stopDictationForSend() {
        if speech.isRecording || speech.isStarting {
            speech.stop()
        }
        speechBase = ""
        speechDraftActive = false
        speech.transcript = ""
    }

    private func cancelSending() {
        sendTask?.cancel()
        store.cancelAIPendingApproval()
    }

    private func toggleSpeech() {
        if speech.isRecording {
            speech.stop()
        } else {
            speechBase = draft
            speech.transcript = ""
            inputFocused = false
            speechDraftActive = true
            speech.toggle(locale: store.language)
        }
    }

    /// Adds a picked batch to the existing strip. A new picker session starts
    /// empty, so choosing more photos later appends instead of replacing what
    /// is already attached. The photos are processed one at a time and each
    /// successful one is kept even if a later photo cannot be read.
    private func addPickedPhotos(_ items: [PhotosPickerItem]) async {
        guard !items.isEmpty, !isAnalyzingPhotos else { return }
        isAnalyzingPhotos = true
        photoError = nil
        defer {
            isAnalyzingPhotos = false
            pickedPhotos = []
        }

        var next = pendingPhotos
        var failures = 0
        var duplicates = 0
        var overflow = 0
        for item in items {
            guard !Task.isCancelled else { return }
            let assetID = item.itemIdentifier.map { "asset:\($0)" }
            if let assetID, next.contains(where: { $0.id == assetID }) {
                duplicates += 1
                continue
            }
            guard next.count < lumiAIPhotoLimit else {
                overflow += 1
                continue
            }
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let original = UIImage(data: data) else {
                failures += 1
                continue
            }
            guard !Task.isCancelled else { return }
            let id = assetID ?? "data:\(data.hashValue)"
            if next.contains(where: { $0.id == id }) {
                duplicates += 1
                continue
            }
            let prepared = original.preparingThumbnail(of: CGSize(width: 1400, height: 1400)) ?? original
            let summary = await LumiImageAnalyzer.summarize(prepared)
            guard !Task.isCancelled else { return }
            next.append(PendingAIPhoto(id: id, image: prepared, summary: summary))
            pendingPhotos = next
        }

        var notices: [String] = []
        if failures > 0 {
            notices.append(L10nFormat("有 %lld 张照片没能读取，请换一张再试。", failures))
        }
        if overflow > 0 {
            notices.append(L10nFormat("最多可选 %lld 张照片，超出的没有添加。", lumiAIPhotoLimit))
        }
        if duplicates > 0 {
            notices.append(L10nFormat("有 %lld 张照片已经在附件里，没有重复添加。", duplicates))
        }
        photoError = notices.isEmpty ? nil : notices.joined(separator: " ")
    }
}

/// First-send consent and always-available "what will be sent" preview for
/// DeepSeek. The original photo never leaves the phone; when the user taps
/// send with an attachment, the compressed copy is uploaded for reading and
/// the local Vision summary stays visible in the composer.
struct AIDataScopeSheet: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.dismiss) private var dismiss
    let isForSending: Bool
    let imageCount: Int
    let onConfirm: () -> Void
    let onDecline: () -> Void
    @State private var showPreview = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Label(L10n(isForSending ? "发送到 DeepSeek 前，确认一下" : "小光能读取哪些内容"), systemImage: "hand.raised.fill")
                            .font(LumiTheme.font(size: 20, weight: .bold, design: .rounded))
                            .foregroundStyle(.primary)
                        Text(L10n(isForSending
                             ? "你的聊天记录只在你点「发送」时才会发给 DeepSeek。余额查询只发送 API Key。这是第一次发送消息，先请你确认；不同意也能继续用本机小光。"
                             : "这四类摘要由你决定是否随消息附带。关闭的类别不会自动发送；修改只影响之后的消息，不会改动你的日子、待办、照片或设置。"))
                            .font(LumiTheme.font(size: 12))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .lumiCard(corner: 22, padding: 16)

                    Text(L10n(isForSending ? "由你决定是否附带" : "可附带的摘要"))
                        .font(LumiTheme.font(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(LumiTheme.accentForeground)
                        .padding(.horizontal, 4)

                    VStack(spacing: 0) {
                        scopeToggle(title: "日子、日记与主卡", detail: "标题、日期、备注和最近 8 条日记摘要（最多 50 个日子）", isOn: Binding(get: { store.aiShareEvents }, set: { store.setAIShareEvents($0) }))
                        Divider().opacity(0.45)
                        scopeToggle(title: "待办", detail: "待办标题、截止日期、优先标记与说明摘要", isOn: Binding(get: { store.aiShareTodos }, set: { store.setAIShareTodos($0) }))
                        Divider().opacity(0.45)
                        scopeToggle(title: "照片备注", detail: "最多 16 条照片私有备注的文字摘要", isOn: Binding(get: { store.aiSharePhotoNotes }, set: { store.setAISharePhotoNotes($0) }))
                        Divider().opacity(0.45)
                        scopeToggle(title: "设置、专注与联网摘要", detail: "设置值、今日与近 7 天专注、计时器、纸条、小组件与热点摘要", isOn: Binding(get: { store.aiShareSettings }, set: { store.setAIShareSettings($0) }))
                    }
                    .lumiCard(corner: 22, padding: 4)

                    VStack(alignment: .leading, spacing: 7) {
                        Label(L10n("一定会发送"), systemImage: "paperplane.fill")
                            .font(LumiTheme.font(size: 12.5, weight: .semibold, design: .rounded))
                        if imageCount > 0 {
                            Label(
                                L10nFormat("这次会把 %lld 张本机压缩的图片发给 DeepSeek Flash 识图。", imageCount),
                                systemImage: "photo.stack"
                            )
                            .font(LumiTheme.font(size: 11.5, weight: .semibold))
                            .foregroundStyle(LumiTheme.accentForeground)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        Text(L10n("你输入的文字、最近的聊天上下文和日期时间。若你主动附上照片，还会发送本机压缩后的图片给 DeepSeek 识图；不附照片就不会上传图片，也不会读取相册原图。"))
                            .font(LumiTheme.font(size: 11.5))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                            .fixedSize(horizontal: false, vertical: true)
                        Divider().opacity(0.45)
                        Label(L10n("不会发送"), systemImage: "lock.fill")
                            .font(LumiTheme.font(size: 12.5, weight: .semibold, design: .rounded))
                        Text(L10n("DeepSeek API Key、锁屏密码、面容 ID；不会在后台自动上传，也不会自动读取相册。"))
                            .font(LumiTheme.font(size: 11.5))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(L10n("余额查询：保存 Key 或点刷新时，会用 API Key 向 DeepSeek 读取账户剩余余额，不会附带任何拾光记录。"))
                            .font(LumiTheme.font(size: 11.5))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .lumiCard(corner: 20, padding: 14)

                    DisclosureGroup(isExpanded: $showPreview) {
                        Text(store.aiContextPreview())
                            .font(LumiTheme.font(size: 10.5))
                            .foregroundStyle(.primary.opacity(0.86))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 8)
                    } label: {
                        Label(L10n("查看将发送的文本摘要"), systemImage: "doc.text.magnifyingglass")
                            .font(LumiTheme.font(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(LumiTheme.accentForeground)
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(LumiTheme.card))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))

                    Button {
                        onConfirm()
                    } label: {
                        Label(L10n(isForSending ? "同意并发送" : "保存范围"), systemImage: isForSending ? "checkmark.shield.fill" : "checkmark")
                    }
                    .buttonStyle(LumiPrimaryButtonStyle(fullWidth: true))

                    if isForSending {
                        Button {
                            onDecline()
                        } label: {
                            Label(L10n("先用本机小光（不上传）"), systemImage: "iphone.gen3")
                        }
                        .buttonStyle(LumiSecondaryButtonStyle(fullWidth: true))
                    }

                    Text(L10n(isForSending
                         ? "这次确认只出现一次；以后可在聊天里的「范围」改变。本机小光不需要同意，也不会上传。"
                         : "修改只影响之后发送的消息；可在聊天里的「范围」再调整。"))
                        .font(LumiTheme.font(size: 10.5))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(20)
            }
            .background(LumiTheme.background.ignoresSafeArea())
            .navigationTitle(L10n(isForSending ? "发送前确认" : "小光的数据范围"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    LumiToolbarAction(title: "取消", symbol: "xmark", kind: .neutral) { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(32)
    }

    private func scopeToggle(title: String, detail: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n(title))
                    .font(LumiTheme.font(size: 13.5, weight: .semibold))
                Text(L10n(detail))
                    .font(LumiTheme.font(size: 10.5))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(LumiTheme.accentSolid)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(minHeight: 52)
    }
}

private struct AIAttachmentThumbnailGrid: View {
    let data: [Data]
    let isUser: Bool

    var body: some View {
        let columnCount = max(1, min(3, data.count))
        let columns = Array(repeating: GridItem(.fixed(56), spacing: 6), count: columnCount)
        LazyVGrid(columns: columns, alignment: isUser ? .trailing : .leading, spacing: 6) {
            ForEach(Array(data.enumerated()), id: \.offset) { index, item in
                if let image = UIImage(data: item) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .strokeBorder(Color.white.opacity(isUser ? 0.22 : 0), lineWidth: 0.8)
                        )
                        .accessibilityLabel(L10nFormat("第 %lld 张照片", index + 1))
                }
            }
        }
    }
}

struct AIBubble: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let message: AIMessage

    var body: some View {
        let isUser = message.role == "user"
        HStack(alignment: .bottom, spacing: 6) {
            if isUser { Spacer(minLength: 22) }
            if isUser { actionMenu }
            bubbleContent(isUser: isUser)
            if !isUser { actionMenu }
            if !isUser { Spacer(minLength: 22) }
        }
        .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
    }

    @ViewBuilder
    private func bubbleContent(isUser: Bool) -> some View {
        let photoThumbnails = message.attachmentThumbnails ?? []
        let photoCount = message.attachmentCount ?? (photoThumbnails.isEmpty
            ? ((message.attachmentLabel == nil && message.attachmentSummary == nil) ? 0 : 1)
            : photoThumbnails.count)
        VStack(alignment: isUser ? .trailing : .leading, spacing: 5) {
            if !photoThumbnails.isEmpty {
                AIAttachmentThumbnailGrid(data: photoThumbnails, isUser: isUser)
            }
            if let label = message.attachmentLabel {
                Label(
                    photoCount > 1
                        ? L10nFormat("%@ · %lld 张", L10n(label), photoCount)
                        : L10n(label),
                    systemImage: "photo.fill"
                )
                    .font(LumiTheme.font(size: 10.5, weight: .semibold))
                    .foregroundStyle(isUser ? Color.white.opacity(0.82) : LumiTheme.secondaryLabel)
                    .padding(.horizontal, 4)
            }
            if !isUser, message.engine == .local {
                Label("本机回答 · 未上传", systemImage: "iphone.gen3")
                    .font(LumiTheme.font(size: 9.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .padding(.horizontal, 4)
            }
            Text(message.text)
                .font(LumiTheme.font(size: 14))
                .foregroundStyle(isUser ? Color.white : Color.primary)
                .textSelection(.enabled)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(isUser ? LumiTheme.accent : LumiTheme.card)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(isUser ? Color.clear : LumiTheme.stroke, lineWidth: 0.8)
                )
        }
        .contextMenu {
            Button {
                copyMessage()
            } label: {
                Label("复制", systemImage: "doc.on.doc")
            }
            Button(role: .destructive) {
                deleteMessage()
            } label: {
                Label("删除", systemImage: "trash")
            }
            .disabled(store.isAISending)
        }
    }

    private var actionMenu: some View {
        Menu {
            Button {
                copyMessage()
            } label: {
                Label("复制", systemImage: "doc.on.doc")
            }
            Button(role: .destructive) {
                deleteMessage()
            } label: {
                Label("删除", systemImage: "trash")
            }
            .disabled(store.isAISending)
        } label: {
            Image(systemName: "ellipsis")
                .font(LumiTheme.font(size: 12, weight: .bold))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .frame(width: 26, height: 26)
                .background(Circle().fill(LumiTheme.card))
                .overlay(Circle().strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
                .shadow(color: .black.opacity(0.06), radius: 4, x: 0, y: 2)
        }
        .accessibilityLabel("消息操作")
    }

    private func copyMessage() {
        UIPasteboard.general.string = message.text
        store.showToast("已复制这条消息。", symbol: "doc.on.doc.fill")
    }

    private func deleteMessage() {
        withAnimation(reduceMotion ? nil : LumiMotion.quick) {
            store.deleteAIMessage(message.id)
        }
    }
}

struct AIApprovalCard: View {
    let request: AIApprovalRequest
    let onConfirm: () -> Void
    let onCancel: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    private var accent: Color {
        request.destructive ? Color(red: 0.78, green: 0.25, blue: 0.29) : LumiTheme.accentSolid
    }

    /// Keep a short approval compact, but give long user content a bounded
    /// scroll area. The two decision buttons stay outside it and remain
    /// reachable even with voice-over and accessibility text sizes.
    private var detailHeight: CGFloat {
        let visualLines = request.detail.split(separator: "\n", omittingEmptySubsequences: false).reduce(0) { total, line in
            total + max(1, Int(ceil(Double(line.count) / 25.0)))
        }
        return min(220, max(58, CGFloat(visualLines) * 20 + 26))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .top, spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(accent.opacity(0.14))
                    Image(systemName: request.icon)
                        .font(LumiTheme.font(size: 17, weight: .semibold))
                        .foregroundStyle(accent)
                }
                .frame(width: 42, height: 42)
                VStack(alignment: .leading, spacing: 3) {
                    Text("请确认小光的操作")
                        .font(LumiTheme.font(size: 10.5, weight: .bold, design: .rounded))
                        .tracking(0.7)
                        .foregroundStyle(LumiTheme.secondaryLabel)
                    Text(request.title)
                        .font(LumiTheme.font(size: 16.5, weight: .bold, design: .rounded))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            ScrollView(.vertical) {
                Text(request.detail)
                    .font(LumiTheme.font(size: 12.5))
                    .foregroundStyle(.primary.opacity(0.88))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .frame(height: detailHeight)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(LumiTheme.raised.opacity(0.68)))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
            .accessibilityLabel("操作详情")

            Text("只有点了确认，小光才会真正修改你的数据。")
                .font(LumiTheme.font(size: 10.5))
                .foregroundStyle(LumiTheme.secondaryLabel)

            HStack(spacing: 9) {
                Button(action: onCancel) {
                    Label("取消", systemImage: "xmark")
                }
                .buttonStyle(LumiSecondaryButtonStyle(fullWidth: true))
                Button(action: onConfirm) {
                    Label(
                        L10n(request.destructive ? "确认删除" : "确认执行"),
                        systemImage: request.destructive ? "trash.fill" : "checkmark"
                    )
                }
                .buttonStyle(LumiPrimaryButtonStyle(fullWidth: true, destructive: request.destructive))
            }
        }
        .padding(17)
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(LumiTheme.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(LumiTheme.strokeStrong, lineWidth: 0.8)
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.38 : 0.20), radius: 28, x: 0, y: 12)
        .accessibilityElement(children: .contain)
    }
}
