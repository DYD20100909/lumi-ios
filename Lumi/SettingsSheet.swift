import SwiftUI
import UIKit

struct SettingsSheet: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirmReset = false

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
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
        .background(LumiInterfaceStyleBridge(style: uiOverrideStyle).frame(width: 0, height: 0))
        .alert("重置所有数据？", isPresented: $confirmReset) {
            Button("取消", role: .cancel) {}
            Button("重置", role: .destructive) { store.resetAll() }
        } message: {
            Text("所有日子、专注记录与设置都会回到初始状态，且无法撤销。")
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
                .font(LumiTheme.font(size: 11.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
            Divider().overlay(LumiTheme.stroke)
            Text("强调色")
                .font(LumiTheme.font(size: 11, weight: .bold, design: .rounded))
                .tracking(0.6)
                .foregroundStyle(LumiTheme.secondaryLabel)
            HStack(spacing: 6) {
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
                                    .font(LumiTheme.font(size: 11, weight: .bold))
                                    .foregroundStyle(.white)
                                    .shadow(color: .black.opacity(0.25), radius: 2)
                            }
                        }
                        .frame(width: 40, height: 40)
                        .background(Circle().fill(LumiTheme.raised.opacity(0.7)))
                        .overlay(Circle().strokeBorder(selected ? presetColor(preset.hex) : Color.clear, lineWidth: 2))
                    }
                    .buttonStyle(LumiPressStyle(scale: 0.88))
                    .accessibilityLabel("强调色：\(preset.name)\(selected ? "，已选中" : "")")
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
                .font(LumiTheme.font(size: 10.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
            Divider().overlay(LumiTheme.stroke)
            Text("界面字体")
                .font(LumiTheme.font(size: 11, weight: .bold, design: .rounded))
                .tracking(0.6)
                .foregroundStyle(LumiTheme.secondaryLabel)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(LumiFontChoice.allCases) { choice in
                        let selected = (store.state.settings.fontChoice ?? .system) == choice
                        Button {
                            store.setFontChoice(choice)
                        } label: {
                            VStack(spacing: 2) {
                                Text(choice.title)
                                    .font(LumiTheme.font(size: 16, weight: .semibold, choice: choice))
                                Text("拾光 日子")
                                    .font(LumiTheme.font(size: 9.5, choice: choice))
                                    .foregroundStyle(LumiTheme.secondaryLabel)
                            }
                            .foregroundStyle(selected ? LumiTheme.accent : Color.primary)
                            .padding(.horizontal, 12)
                            .frame(minWidth: 68, minHeight: 50)
                            .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(selected ? LumiTheme.accent.opacity(0.12) : LumiTheme.raised.opacity(0.65)))
                            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(selected ? LumiTheme.accent.opacity(0.55) : Color.clear, lineWidth: 1.4))
                        }
                        .buttonStyle(LumiPressStyle(scale: 0.94))
                        .accessibilityLabel("界面字体：\(choice.title)\(selected ? "，已选中" : "")")
                    }
                }
                .padding(.vertical, 2)
            }
            Text("宋体、楷体等字体来自系统字体库；机身上没有的字体自动回退到系统字体，不会出现方框。")
                .font(LumiTheme.font(size: 10.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .lumiCard(corner: 24, padding: 18)
    }

    private let accentPresets: [(name: String, hex: String)] = [
        ("蔷薇", "#DB6382"), ("薄荷", "#3DA88A"), ("海盐", "#4D86D9"),
        ("紫藤", "#8B6FD6"), ("琥珀", "#D58A2E"), ("石墨", "#6E7A89"),
    ]

    private func presetColor(_ hex: String) -> Color {
        Color(hex: hex) ?? LumiTheme.accent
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
                        .font(LumiTheme.font(size: 10.5))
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
                        .font(LumiTheme.font(size: 10.5))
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
                                .font(LumiTheme.font(size: 10.5, weight: .medium))
                        }
                        .foregroundStyle(selected ? Color.white : LumiTheme.secondaryLabel)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(selected ? LumiTheme.accent : LumiTheme.raised.opacity(0.72)))
                    }
                    .buttonStyle(LumiPressStyle(scale: 0.94))
                    .accessibilityLabel("完成铃声：\(style.title)\(selected ? "，已选中" : "")")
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
                        .font(LumiTheme.font(size: 10.5))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
            }
            .tint(LumiTheme.accent)
            Text("通知的铃声使用系统提醒声音；上面的铃声用于应用内完成提示。首次开启时系统会询问是否允许通知。")
                .font(LumiTheme.font(size: 10.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .lumiCard(corner: 24, padding: 18)
    }

    private var dataCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionLabel("数据与备份", symbol: "externaldrive.fill")
            Text("你的日子、专注记录和设置只保存在这台 iPhone 上。导出一份备份，可以把这段拾光好好留住。")
                .font(LumiTheme.font(size: 12.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
            if let url = store.exportFileURL() {
                ShareLink(item: url) {
                    HStack(spacing: 8) {
                        Image(systemName: "square.and.arrow.up")
                        Text("导出备份")
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(LumiTheme.font(size: 11, weight: .semibold))
                            .foregroundStyle(LumiTheme.tertiaryLabel)
                    }
                    .font(LumiTheme.font(size: 14, weight: .semibold))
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

    private var onlineCard: some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: "globe")
                .font(LumiTheme.font(size: 15, weight: .semibold))
                .foregroundStyle(LumiTheme.accent)
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(LumiTheme.accent.opacity(0.12)))
            VStack(alignment: .leading, spacing: 4) {
                Text("关于联网功能")
                    .font(LumiTheme.font(size: 12, weight: .semibold))
                Text("「今日热点」默认关闭，开启后每 30 分钟从 60s API 读取微博热搜或小红书热点，并过滤明显负面词；「联网拾句」从 Hitokoto 取一句诗词；「联网校时」访问 timeapi.io 校准此刻时钟。只发送通用请求，不携带你的日子、专注记录或账号信息。")
                    .font(LumiTheme.font(size: 11.5))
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
                        Text(store.state.settings.hotEnabled ? "已开启 · 可在今天页查看" : "默认关闭 · 需要时再开启")
                            .font(LumiTheme.font(size: 10.5))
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
                        .font(LumiTheme.font(size: 18, weight: .bold, design: .rounded))
                    Text("v1.4.1 · 为 iOS 18 打造")
                        .font(LumiTheme.font(size: 10.5, weight: .medium))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
                Spacer()
            }
            Text("记下想见的未来，也珍惜正在发生的今天。愿你珍惜每一个值得记住的日子。")
                .font(LumiTheme.font(size: 12.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .lumiCard(corner: 24, padding: 18)
    }

    private func sectionLabel(_ title: String, symbol: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .font(LumiTheme.font(size: 12, weight: .semibold))
                .foregroundStyle(LumiTheme.accent)
            Text(title)
                .font(LumiTheme.font(size: 11, weight: .bold, design: .rounded))
                .tracking(0.6)
                .foregroundStyle(LumiTheme.secondaryLabel)
        }
    }
}
