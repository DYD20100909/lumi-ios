import SwiftUI

struct WidgetGuideView: View {
    private let items: [(symbol: String, title: String, detail: String)] = [
        ("hourglass", "那一天 · 可配置单日", "小号、中号、锁屏圆形 / 矩形 / 行内。长按组件 → 编辑小组件，可选择任意一个倒数日或纪念日，并切换经典、便笺、极简样式。"),
        ("list.bullet.rectangle.portrait.fill", "日子清单 · 可配置多日", "中号与大号。长按编辑可自选想一起看见的日子；不选时自动按时间显示最近的条目。"),
        ("timer", "专注 · 可配置统计", "小号、中号与锁屏。看见正在进行的专注或暂停状态；长按编辑可选择是否显示今日专注分钟数与次数。"),
        ("platter.filled.bottom.iphone", "实况框与灵动岛", "在专注页开始专注后自动出现，结束、暂停或跳过会实时更新；需要系统设置允许「实时活动」。"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("把重要的日子，放在抬眼就能看见的地方")
                    .font(LumiTheme.font(size: 24, weight: .bold, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
                Text("添加方法：在 iPhone 主屏幕或锁屏长按空白处 → 左上角「编辑 / +」→ 搜索「拾光 Lumi」→ 选择尺寸并添加。添加后再次长按组件并点「编辑小组件」，就能自己挑选日子、显示数量和样式。")
                    .font(LumiTheme.font(size: 13))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: item.symbol)
                            .font(LumiTheme.font(size: 16, weight: .semibold))
                            .foregroundStyle(LumiTheme.accent)
                            .frame(width: 40, height: 40)
                            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(LumiTheme.accent.opacity(0.12)))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(L10n(item.title))
                                .font(LumiTheme.font(size: 15, weight: .bold, design: .rounded))
                            Text(L10n(item.detail))
                                .font(LumiTheme.font(size: 12))
                                .foregroundStyle(LumiTheme.secondaryLabel)
                                .lineSpacing(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(14)
                    .lumiCard(corner: 21, padding: 0)
                }
                Text("小组件由 Daniel 设计开发。若使用免费 Apple ID 签名且系统不提供 App Group，静态桌面组件可能无法读取 App 的数据；App 内倒数、提醒与实况框仍可正常使用。")
                    .font(LumiTheme.font(size: 11))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
        }
        .background(LumiTheme.background.ignoresSafeArea())
        .navigationTitle("小组件")
        .navigationBarTitleDisplayMode(.inline)
    }
}
