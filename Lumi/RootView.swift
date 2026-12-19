import SwiftUI

struct RootView: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var hostColorScheme
    @Namespace private var tabNamespace
    @State private var showSettings = false
    @State private var showSplash = true

    var body: some View {
        ZStack {
            LumiBackground()

            VStack(spacing: 0) {
                TopBar(showSettings: $showSettings)
                ZStack(alignment: .top) {
                    Group {
                        switch store.tab {
                        case .today:
                            TodayView()
                        case .countdowns:
                            CountdownsView()
                        case .anniversaries:
                            AnniversariesView()
                        case .focus:
                            FocusView()
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
            }

            VStack {
                Spacer()
                FloatingTabBar(namespace: tabNamespace)
            }
            .padding(.bottom, 8)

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
        }
        .preferredColorScheme(store.state.settings.appearance.colorScheme)
        .tint(LumiTheme.accent)
        .environment(\.locale, Locale(identifier: "zh-Hans"))
        .sheet(isPresented: $showSettings) {
            SettingsSheet()
                .environmentObject(store)
                .environment(\.colorScheme, resolvedSheetScheme)
                .preferredColorScheme(resolvedSheetScheme)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
            store.tick()
        }
        .task {
            try? await Task.sleep(nanoseconds: 280_000_000)
            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .easeOut(duration: 0.28)) {
                showSplash = false
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.18) : .snappy(duration: 0.32, extraBounce: 0.02), value: store.toast)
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
}

struct TopBar: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.colorScheme) private var hostColorScheme
    @Binding var showSettings: Bool
    @State private var showAIChat = false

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
                Button {
                    store.select(.focus)
                } label: {
                    HStack(spacing: 5) {
                        LiveDot(color: store.state.timer.mode.colors[0])
                        Text(LumiLogic.clockString(store.currentRemaining))
                            .font(LumiTheme.font(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                    }
                    .foregroundStyle(store.state.timer.mode.colors[0])
                    .padding(.horizontal, 10)
                    .frame(height: 36)
                    .background(Capsule().fill(store.state.timer.mode.colors[0].opacity(0.12)))
                    .overlay(Capsule().strokeBorder(store.state.timer.mode.colors[0].opacity(0.20), lineWidth: 0.8))
                }
                .buttonStyle(LumiPressStyle())
                .accessibilityLabel("计时进行中，点击回到专注")
                .transition(.scale(scale: 0.9).combined(with: .opacity))
            }

            Button {
                LumiFeedback.tap()
                showAIChat = true
            } label: {
                Image(systemName: "sparkles")
                    .font(LumiTheme.font(size: 15, weight: .semibold))
                    .foregroundStyle(LumiTheme.accent)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(LumiTheme.card.opacity(0.86)))
                    .overlay(Circle().strokeBorder(LumiTheme.accent.opacity(0.24), lineWidth: 0.8))
            }
            .buttonStyle(LumiPressStyle(scale: 0.9))
            .accessibilityLabel("打开小光 AI 聊天")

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
            .accessibilityLabel("外观：\(store.state.settings.appearance.title)")

            Button {
                LumiFeedback.tap()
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
    }

    private var resolvedTopScheme: ColorScheme {
        switch store.state.settings.appearance {
        case .dark: return .dark
        case .light: return .light
        case .system: return hostColorScheme
        }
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
                    .foregroundStyle(store.tab == tab ? LumiTheme.accent : LumiTheme.secondaryLabel)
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
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: store.tab)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 0.8)
        )
        .shadow(color: .black.opacity(0.15), radius: 20, x: 0, y: 9)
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

struct AIChatSheet: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var keyDraft = ""
    @State private var showKeyEditor = false
    @FocusState private var inputFocused: Bool

    private let suggestions = [
        "帮我想一句今天可以送给自己的话",
        "今天适合记下一个什么样的纪念日？",
        "给我一个 5 分钟就能开始的小专注建议",
    ]

    var body: some View {
        NavigationStack {
            Group {
                if showKeyEditor || !store.aiKeyConfigured {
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
                    Button("关闭") { dismiss() }
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(showKeyEditor ? "返回" : "Key") {
                        withAnimation(.easeOut(duration: 0.18)) { showKeyEditor.toggle() }
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(LumiTheme.accent)
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(32)
    }

    private var keySetup: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles")
                        .font(LumiTheme.font(size: 22, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 48)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(LumiTheme.accent))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("小光 · DeepSeek")
                            .font(LumiTheme.font(size: 20, weight: .bold, design: .rounded))
                        Text("一个温柔的聊天小助手，用 deepseek-chat 模型。")
                            .font(LumiTheme.font(size: 12))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                    }
                }
                Text("聊天需要你自己的 DeepSeek API Key。它只保存在这台 iPhone 的钥匙串里，不会写入日子数据，也不会显示在聊天记录中。没配 Key 时不会发出任何 AI 请求。")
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
                    Label(error, systemImage: "exclamationmark.circle.fill")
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
                        .foregroundStyle(LumiTheme.accent)
                }
                Text("小光不会自动读取你的日子、专注记录或照片；只有你在聊天里输入的内容会发送给 DeepSeek。AI 的回答可能有误，请自行判断。")
                    .font(LumiTheme.font(size: 10.5))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private var chatArea: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        if store.aiMessages.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("今天想聊点什么？")
                                    .font(LumiTheme.font(size: 22, weight: .bold, design: .rounded))
                                Text("我不会主动读取你的私人记录。下面这些可以先试试：")
                                    .font(LumiTheme.font(size: 12))
                                    .foregroundStyle(LumiTheme.secondaryLabel)
                                ForEach(suggestions, id: \.self) { suggestion in
                                    Button {
                                        send(suggestion)
                                    } label: {
                                        HStack(spacing: 8) {
                                            Image(systemName: "sparkles")
                                                .foregroundStyle(LumiTheme.accent)
                                            Text(suggestion)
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
                                Text("小光正在想…")
                                    .font(LumiTheme.font(size: 12))
                                    .foregroundStyle(LumiTheme.secondaryLabel)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(LumiTheme.card))
                        }
                        if let error = store.aiError {
                            Label(error, systemImage: "exclamationmark.circle.fill")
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
                .onChange(of: store.aiMessages.count) { _, _ in
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("ai-bottom", anchor: .bottom) }
                }
                .onChange(of: store.isAISending) { _, sending in
                    if sending { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("ai-bottom", anchor: .bottom) } }
                }
            }

            HStack(alignment: .bottom, spacing: 8) {
                TextField("和小光聊点什么…", text: $draft, axis: .vertical)
                    .font(LumiTheme.font(size: 14))
                    .lineLimit(1...4)
                    .focused($inputFocused)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(LumiTheme.card))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
                Button {
                    send(draft)
                } label: {
                    Image(systemName: "arrow.up")
                        .font(LumiTheme.font(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(LumiTheme.accent.opacity(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.isAISending ? 0.35 : 1)))
                }
                .buttonStyle(LumiPressStyle(scale: 0.9))
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || store.isAISending)
                .accessibilityLabel("发送消息")
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 8)
            .background(.ultraThinMaterial)
        }
    }

    private func send(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !store.isAISending else { return }
        draft = ""
        inputFocused = false
        Task { await store.sendAIMessage(text) }
    }
}

struct AIBubble: View {
    let message: AIMessage

    var body: some View {
        let isUser = message.role == "user"
        HStack {
            if isUser { Spacer(minLength: 42) }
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
            if !isUser { Spacer(minLength: 42) }
        }
        .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
    }
}
