import SwiftUI

struct SettingsSheet: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirmReset = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    appearanceCard
                    feedbackCard
                    dataCard
                    onlineCard
                    aboutCard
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
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(LumiTheme.accent)
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(32)
        .alert("重置所有数据？", isPresented: $confirmReset) {
            Button("取消", role: .cancel) {}
            Button("重置", role: .destructive) { store.resetAll() }
        } message: {
            Text("所有日子、专注记录与设置都会回到初始状态，且无法撤销。")
        }
        .preferredColorScheme(store.state.settings.appearance.colorScheme)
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
                .font(.system(size: 11.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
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
                        .font(.system(size: 14, weight: .medium))
                    Text("选择、完成、保存时，用细腻的触感回应你。")
                        .font(.system(size: 10.5))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
            }
            .tint(LumiTheme.accent)
        }
        .lumiCard(corner: 24, padding: 18)
    }

    private var dataCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionLabel("数据与备份", symbol: "externaldrive.fill")
            Text("你的日子、专注记录和设置只保存在这台 iPhone 上。导出一份备份，可以把这段拾光好好留住。")
                .font(.system(size: 12.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
            if let url = store.exportFileURL() {
                ShareLink(item: url) {
                    HStack(spacing: 8) {
                        Image(systemName: "square.and.arrow.up")
                        Text("导出备份")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(LumiTheme.tertiaryLabel)
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 14)
                    .frame(height: 46)
                    .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(LumiTheme.raised.opacity(0.72)))
                }
                .buttonStyle(LumiPressStyle(scale: 0.985))
            }
            Button(role: .destructive) {
                confirmReset = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.counterclockwise")
                    Text("重置所有数据")
                    Spacer()
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.red)
                .padding(.horizontal, 14)
                .frame(height: 46)
                .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(Color.red.opacity(0.08)))
            }
            .buttonStyle(LumiPressStyle(scale: 0.985))
        }
        .lumiCard(corner: 24, padding: 18)
    }

    private var onlineCard: some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: "globe")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(LumiTheme.accent)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(LumiTheme.accent.opacity(0.12)))
            VStack(alignment: .leading, spacing: 4) {
                Text("关于联网功能")
                    .font(.system(size: 12, weight: .semibold))
                Text("「今日热点」默认关闭，开启后每 30 分钟从 60s API 读取微博热搜并过滤明显负面词；「联网拾句」从 Hitokoto 取一句诗词；「联网校时」访问 timeapi.io 校准此刻时钟。只发送通用请求，不携带你的日子、专注记录或账号信息。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                Toggle(isOn: Binding(
                    get: { store.state.settings.hotEnabled },
                    set: { store.setHotEnabled($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("今日热点（微博热搜）")
                            .font(.system(size: 12, weight: .medium))
                        Text(store.state.settings.hotEnabled ? "已开启 · 可在今天页查看" : "默认关闭 · 需要时再开启")
                            .font(.system(size: 10.5))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                    }
                }
                .tint(LumiTheme.accent)
                .padding(.top, 4)
            }
        }
        .lumiCard(corner: 24, padding: 16)
    }

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                BrandTile(size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text("拾光 Lumi")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                    Text("v1.2.0 · 为 iOS 18 打造")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
                Spacer()
            }
            Text("记下想见的未来，也珍惜正在发生的今天。愿你珍惜每一个值得记住的日子。")
                .font(.system(size: 12.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .lumiCard(corner: 24, padding: 18)
    }

    private func sectionLabel(_ title: String, symbol: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(LumiTheme.accent)
            Text(title)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .tracking(0.6)
                .foregroundStyle(LumiTheme.secondaryLabel)
        }
    }
}
