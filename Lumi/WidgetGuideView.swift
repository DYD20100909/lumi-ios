import SwiftUI

struct WidgetGuideView: View {
    @EnvironmentObject private var store: LumiStore

    private let items: [(symbol: String, title: String, detail: String)] = [
        ("hourglass", "那一天 · 显示选定的日子", "小号、中号、锁屏圆形 / 矩形 / 行内。显示这里选定的默认日子；不选时自动挑最近一个未过的日子。"),
        ("list.bullet.rectangle.portrait.fill", "日子清单 · 多日展示", "小号显示第 1 个，中号显示前 3 个，大号显示前 5 个。显示下面「在 App 里选择小组件显示的日子」里设置的第 1～5 个日子；只选一个日子时，中号和大号会自动放大成焦点排版。"),
        ("timer", "专注 · 计时与今日积累", "小号、中号与锁屏。看见正在进行的专注或暂停状态，以及今日专注分钟数与次数。"),
        ("platter.filled.bottom.iphone", "实况框与灵动岛", "在专注页开始专注后自动出现，结束、暂停或跳过会实时更新；需要系统设置允许「实时活动」。"),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("把重要的日子，放在抬眼就能看见的地方")
                    .font(LumiTheme.font(size: 24, weight: .bold, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
        Text("添加方法：主屏幕长按空白处 → 左上角「编辑 / +」→ 搜索「拾光 Lumi」→ 第 1 块添加原来的「那一天」，第 2–5 块添加「拾光 · 那一天 · 第 N 块」。添加后回到本页「多块『那一天』」，给每一块各选一个日子；第 1 块用上面的「那一天 · 默认显示」。这些是普通静态组件，不需要长按编辑，也不受 AppIntent 签名限制。")
                    .font(LumiTheme.font(size: 13))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                Text("上一版带「可编辑」字样的 AppIntent 组件在「全能签」等签名下可能选完变空白；4.7 已把它们从组件画廊移除。要多块不同日子，请添加「拾光 · 那一天 · 第 2 块」到「第 5 块」这些静态槽位。")
                    .font(LumiTheme.font(size: 12.5, weight: .semibold))
                    .foregroundStyle(LumiTheme.accentForeground)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .lumiCard(corner: 18, padding: 0)
                widgetSyncStatus
                NavigationLink {
                    WidgetSelectionView()
                        .environmentObject(store)
                } label: {
                    Label("在 App 里选择小组件显示的日子", systemImage: "checklist")
                }
                .buttonStyle(LumiPrimaryButtonStyle(fullWidth: true))
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: item.symbol)
                            .font(LumiTheme.font(size: 16, weight: .semibold))
                            .foregroundStyle(LumiTheme.accentForeground)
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
                Text("小组件由 Daniel 设计开发。免费 Apple ID 重新签名时，部分侧载工具会移除 App Group；拾光会自动改用同团队的兼容共享通道，无需付费开发者账号。上面的状态会如实显示是否就绪；若暂不可用，先打开一次拾光再看。")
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

    private var widgetSyncStatus: some View {
        let available = LumiWidgetStore.transportReady
        return HStack(spacing: 11) {
            Image(systemName: available ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(LumiTheme.font(size: 18, weight: .semibold))
                .foregroundStyle(available ? Color.green : Color.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n(available ? "小组件数据通道已连通" : "小组件数据通道不可用"))
                    .font(LumiTheme.font(size: 13, weight: .semibold))
                Text(L10n(available ? "桌面组件会读取这里的日子与选日设置，并在回到 App 时刷新。" : "当前签名还没有可用的共享通道，桌面组件只能显示默认占位。请先打开一次拾光；如果仍不可用，重新安装并保持 App 与小组件在同一签名下。"))
                    .font(LumiTheme.font(size: 10.5))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(13)
        .lumiCard(corner: 18, padding: 0)
    }
}

/// In-app defaults for the home-screen widgets. Each widget instance can still
/// override these choices from the system's long-press → Edit Widget flow.
struct WidgetSelectionView: View {
    @EnvironmentObject private var store: LumiStore

    private var events: [DayEvent] {
        store.state.events.sorted { lhs, rhs in
            let a = LumiLogic.moment(for: lhs, at: store.now).sortDate
            let b = LumiLogic.moment(for: rhs, at: store.now).sortDate
            return a < b
        }
    }

    private var selectedIDs: [UUID] {
        Array((store.state.widgetEventIDs ?? []).filter { id in
            events.contains(where: { $0.id == id })
        }.prefix(5))
    }

    private var activeSingleID: UUID? {
        guard let id = store.state.widgetFeaturedEventID, events.contains(where: { $0.id == id }) else { return nil }
        return id
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("桌面小组件显示哪些日子")
                    .font(LumiTheme.font(size: 24, weight: .bold, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
                Text("下面的「那一天 · 默认显示」是第 1 块的；「多块『那一天』」给第 2–5 块分别选日子，「日子清单 · 一起显示」仍供所有旧版日子清单共用。改完会立即刷新；轻点桌面组件打开的就是本页。")
                    .font(LumiTheme.font(size: 13))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                singleCard
                slotCard
                listCard
                if !selectedIDs.isEmpty || activeSingleID != nil || !(store.state.widgetSlotEventIDs ?? [:]).isEmpty {
                    Button(action: resetSelections) {
                        Label("恢复自动选择", systemImage: "arrow.counterclockwise")
                            .font(LumiTheme.font(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(LumiTheme.accentForeground)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Capsule().fill(LumiTheme.accent.opacity(0.10)))
                            .overlay(Capsule().strokeBorder(LumiTheme.accent.opacity(0.20), lineWidth: 0.8))
                    }
                    .buttonStyle(LumiPressStyle(scale: 0.96))
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(LumiTheme.background.ignoresSafeArea())
        .navigationTitle("小组件选日")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var singleCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("那一天 · 默认显示", systemImage: "hourglass")
                .font(LumiTheme.font(size: 15, weight: .bold, design: .rounded))
            Text("不选时显示最近的未过倒数日或纪念日。")
                .font(LumiTheme.font(size: 11.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    singleChip(title: L10n("自动"), selected: activeSingleID == nil) {
                        store.state.widgetFeaturedEventID = nil
                    }
                    ForEach(events) { event in
                        singleChip(title: event.title, selected: activeSingleID == event.id) {
                            selectSingle(event.id)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lumiCard(corner: 24, padding: 16)
    }

    private func activeSlotID(_ slot: Int) -> UUID? {
        guard let id = store.state.widgetSlotEventIDs?[String(slot)], events.contains(where: { $0.id == id }) else { return nil }
        return id
    }

    private var slotCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("多块「那一天」· 第 2–5 块", systemImage: "square.stack.3d.up.fill")
                .font(LumiTheme.font(size: 15, weight: .bold, design: .rounded))
            Text("每块都是普通静态组件：在桌面添加「拾光 · 那一天 · 第 2 块」到「第 5 块」，再在这里给它们各选一个日子。第 1 块仍是上面的「那一天 · 默认显示」。不受 AppIntent 签名限制。")
                .font(LumiTheme.font(size: 11.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(2...5, id: \.self) { slot in
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10nFormat("第 %lld 块", slot))
                        .font(LumiTheme.font(size: 12.5, weight: .semibold, design: .rounded))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            singleChip(title: L10n("自动"), selected: activeSlotID(slot) == nil) {
                                selectSlot(slot, nil)
                            }
                            ForEach(events) { event in
                                singleChip(title: event.title, selected: activeSlotID(slot) == event.id) {
                                    selectSlot(slot, event.id)
                                }
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lumiCard(corner: 24, padding: 16)
    }

    private var listCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("日子清单 · 一起显示", systemImage: "list.bullet.rectangle.portrait.fill")
                .font(LumiTheme.font(size: 15, weight: .bold, design: .rounded))
            Text("这里设置的是所有「日子清单」组件共同显示的内容：第 1 个必选，其余可选「不显示」；只选一个日子时，中号和大号会自动放大成焦点排版。")
                .font(LumiTheme.font(size: 11.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)

            if events.isEmpty {
                Text("还没有日子，先在「日子」里记下一个吧。")
                    .font(LumiTheme.font(size: 12.5))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .padding(.vertical, 10)
            } else {
                let ordered = events
                VStack(spacing: 0) {
                    ForEach(ordered) { event in
                        eventRow(event, selected: selectedIDs.contains(event.id))
                        if event.id != ordered.last?.id {
                            Divider().opacity(0.45)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lumiCard(corner: 24, padding: 16)
    }

    private func singleChip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(LumiTheme.font(size: 12.5, weight: .semibold, design: .rounded))
                .foregroundStyle(selected ? Color.white : Color.primary)
                .lineLimit(1)
                .padding(.horizontal, 13)
                .frame(minHeight: 44)
                .background(Capsule().fill(selected ? LumiTheme.accentSolid : LumiTheme.raised.opacity(0.8)))
                .overlay(Capsule().strokeBorder(selected ? Color.clear : LumiTheme.stroke, lineWidth: 0.8))
        }
        .buttonStyle(LumiPressStyle(scale: 0.96))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func eventRow(_ event: DayEvent, selected: Bool) -> some View {
        Button {
            toggleList(event)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: event.kind.symbol)
                    .font(LumiTheme.font(size: 12, weight: .semibold))
                    .foregroundStyle(event.primaryColor)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(event.primaryColor.opacity(0.14)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(event.title)
                        .font(LumiTheme.font(size: 14, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text((event.kind == .countdown ? L10n("倒数日") : L10n("纪念日")) + " · " + LumiLogic.cnDate(event.date, includeYear: true))
                        .font(LumiTheme.font(size: 10.5))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(LumiTheme.font(size: 18, weight: .semibold))
                    .foregroundStyle(selected ? LumiTheme.accentForeground : LumiTheme.tertiaryLabel)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func selectSingle(_ id: UUID) {
        if store.state.settings.haptics { LumiFeedback.selection() }
        let deselect = activeSingleID == id
        store.state.widgetFeaturedEventID = deselect ? nil : id
        if deselect {
            store.showToast("「那一天」已恢复自动选择。", symbol: "hourglass")
        } else if let event = events.first(where: { $0.id == id }) {
            store.showToast(L10nFormat("「那一天」将显示：%@", event.title), symbol: "hourglass")
        }
    }

    private func toggleList(_ event: DayEvent) {
        var ids = selectedIDs
        if let index = ids.firstIndex(of: event.id) {
            ids.remove(at: index)
        } else {
            guard ids.count < 5 else {
                store.showToast("大号小组件最多显示 5 个日子，先取消一个吧。", symbol: "square.grid.2x2.fill")
                return
            }
            ids.append(event.id)
            if store.state.settings.haptics { LumiFeedback.selection() }
        }
        store.state.widgetEventIDs = ids
        if ids.isEmpty {
            store.showToast("日子清单未选日子时会自动显示全部；也可以再点一个日子。", symbol: "checklist")
        } else {
            store.showToast(L10nFormat("日子清单已更新：%lld 个日子。", ids.count), symbol: "checklist")
        }
    }

    private func selectSlot(_ slot: Int, _ id: UUID?) {
        if store.state.settings.haptics { LumiFeedback.selection() }
        var slots = store.state.widgetSlotEventIDs ?? [:]
        let key = String(slot)
        if let id {
            if slots[key] == id { slots.removeValue(forKey: key) } else { slots[key] = id }
        } else {
            slots.removeValue(forKey: key)
        }
        store.state.widgetSlotEventIDs = slots.isEmpty ? nil : slots
        if let event = events.first(where: { $0.id == id }) {
            store.showToast(L10nFormat("「那一天」将显示：%@", event.title), symbol: "hourglass")
        } else {
            store.showToast("这一块已恢复自动选择。", symbol: "hourglass")
        }
    }

    private func resetSelections() {
        store.state.widgetEventIDs = nil
        store.state.widgetFeaturedEventID = nil
        store.state.widgetSlotEventIDs = nil
        store.showToast("已恢复为自动选择。", symbol: "arrow.counterclockwise")
    }
}
