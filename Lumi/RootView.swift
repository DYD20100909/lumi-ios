import SwiftUI

struct RootView: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
                    .transition(.opacity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .animation(reduceMotion ? .easeOut(duration: 0.15) : .easeOut(duration: 0.22), value: store.tab)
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
                            .font(.system(size: 25, weight: .bold, design: .rounded))
                            .foregroundStyle(.primary)
                        Text("把日子，过成闪闪发光的纪念。")
                            .font(.system(size: 13, weight: .medium))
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
        .sheet(isPresented: $showSettings) {
            SettingsSheet()
                .environmentObject(store)
                .id(store.state.settings.appearance)
                .preferredColorScheme(store.state.settings.appearance.colorScheme)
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
}

struct TopBar: View {
    @EnvironmentObject private var store: LumiStore
    @Binding var showSettings: Bool

    var body: some View {
        HStack(spacing: 10) {
            BrandTile(size: 31)
            VStack(alignment: .leading, spacing: 0) {
                Text("拾光")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                Text("LUMI")
                    .font(.system(size: 8, weight: .bold, design: .rounded))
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
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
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
                    .font(.system(size: 15, weight: .semibold))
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
                    .font(.system(size: 16, weight: .semibold))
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
                    withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .snappy(duration: 0.32, extraBounce: 0.03)) {
                        store.select(tab)
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.symbol)
                            .font(.system(size: 18, weight: .semibold))
                            .symbolEffect(.bounce, value: reduceMotion ? false : store.tab == tab)
                        Text(tab.title)
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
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
                .font(.system(size: 14, weight: .semibold))
            Text(toast.text)
                .font(.system(size: 13, weight: .medium))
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
