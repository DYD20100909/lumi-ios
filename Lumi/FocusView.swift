import SwiftUI

struct FocusView: View {
    @EnvironmentObject private var store: LumiStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SectionTitle(
                    kicker: "FOCUS",
                    title: "专注",
                    subtitle: "把注意力交还给此刻，把时间还给自己。"
                )
                FocusTimerCard()
                FocusStatsCard()
                FocusSettingsCard()
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
        .padding(.bottom, LumiLayout.tabContentBottomClearance)
        }
        .lumiScrollMemory("focus")
        .scrollDismissesKeyboard(.interactively)
        .lumiScrollClock()
    }
}

struct FocusTimerCard: View {
    @EnvironmentObject private var store: LumiStore
    @EnvironmentObject private var clock: LumiClock
    @Environment(\.lumiTabActive) private var tabActive
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var modeSpace
    @State private var breathing = false
    @State private var celebrated = false

    var body: some View {
        let timer = store.state.timer
        let mode = timer.mode
        let running = timer.running
        // Use the round's saved total while paused/running. Recomputing from
        // Settings here made a paused round flip back to idle after the user
        // shortened the duration for the next round.
        let total = timer.totalDuration > 0 ? timer.totalDuration : LumiLogic.duration(for: mode, settings: store.state.settings)
        let rawNow = clock.now
        let remaining = store.currentRemaining(at: rawNow)
        let progress = store.currentProgress(at: rawNow)
        let paused = !running && remaining < total
        let now = rawNow.addingTimeInterval(store.state.online.clockOffset)
        let finish = now.addingTimeInterval(remaining)

        VStack(spacing: 14) {
            HStack(spacing: 6) {
                Image(systemName: mode.symbol)
                    .font(LumiTheme.font(size: 13, weight: .semibold))
                    .foregroundStyle(mode.colors[0])
                Text(mode.kicker)
                    .font(LumiTheme.font(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                Spacer()
                Text(L10nFormat("%lld / %lld 轮", timer.cycleDone, store.state.settings.cycles))
                    .font(LumiTheme.font(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .monospacedDigit()
            }

            modeSwitcher
            if running {
                Text("计时进行中，先暂停或重置后再切换模式")
                    .font(LumiTheme.font(size: 10, weight: .medium))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .transition(.opacity)
            }

            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    Image(systemName: "clock")
                    Text(L10nFormat("现在 %@", LumiLogic.hmsString(now)))
                        .monospacedDigit()
                }
                Spacer(minLength: 4)
                HStack(spacing: 4) {
                    Image(systemName: "flag.checkered")
                    Text(L10nFormat("预计结束 %@", LumiLogic.hmString(finish)))
                        .monospacedDigit()
                }
            }
            .font(LumiTheme.font(size: 10.5, weight: .medium))
            .foregroundStyle(LumiTheme.secondaryLabel)

            ZStack {
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [mode.colors[0].opacity(0.26), .clear],
                            center: .center, startRadius: 35, endRadius: 172
                        )
                    )
                    .frame(width: 310, height: 310)
                    .scaleEffect(breathing ? 1.04 : 0.975)
                    .opacity(running ? 1 : 0)
                    .animation(reduceMotion || !tabActive ? nil : Animation.easeInOut(duration: 3).repeatForever(autoreverses: true), value: breathing)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: running)
                    .allowsHitTesting(false)

                ProgressRing(progress: progress, colors: mode.colors, lineWidth: 15)
                    .frame(width: 250, height: 250)

                VStack(spacing: 5) {
                    Text(mode == .focus ? L10n("专 注") : mode.title)
                        .font(LumiTheme.font(size: 10, weight: .bold, design: .rounded))
                        .tracking(1.5)
                        .foregroundStyle(LumiTheme.secondaryLabel)
                    Text(LumiLogic.clockString(remaining))
                        .font(LumiTheme.font(size: 54, weight: .bold, design: .rounded))
                        .tracking(-1.6)
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                        .animation(reduceMotion ? nil : LumiMotion.numericFast, value: remaining)
                    HStack(spacing: 5) {
                        if running {
                            LiveDot(color: mode.colors[0])
                            Text(mode.runningTitle)
                        } else if paused {
                            Image(systemName: "pause.fill").font(LumiTheme.font(size: 8, weight: .bold))
                            Text(L10n("已暂停 · 轻轻继续"))
                        } else {
                            Text(L10n("准备好了吗"))
                        }
                    }
                    .font(LumiTheme.font(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(running ? mode.colors[0] : LumiTheme.secondaryLabel)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 2)
            .scaleEffect(celebrated ? 1.035 : 1)
            .animation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.5), value: celebrated)

            HStack(spacing: 12) {
                Button {
                    store.resetTimer()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(LumiTheme.font(size: 15, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 46, height: 46)
                        .background(Circle().fill(LumiTheme.card.opacity(0.76)))
                        .overlay(Circle().strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
                }
                .buttonStyle(LumiPressStyle())
                .accessibilityLabel("重置本轮")

                Button {
                    store.toggleTimer()
                } label: {
                    Label(running ? L10n("暂停") : (paused ? mode.resumeTitle : mode.startTitle), systemImage: running ? "pause.fill" : "play.fill")
                }
                .buttonStyle(LumiPrimaryButtonStyle(fullWidth: true))

                Button {
                    store.skipTimer()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(LumiTheme.font(size: 14, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 46, height: 46)
                        .background(Circle().fill(LumiTheme.card.opacity(0.76)))
                        .overlay(Circle().strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
                }
                .buttonStyle(LumiPressStyle())
                .accessibilityLabel("跳过本轮")
            }

            cycleDots(mode: mode, timer: timer)

            Text(mode.note)
                .font(LumiTheme.font(size: 12))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
        .lumiTintedCard(mode.colors, corner: 30, padding: 20)
        .onAppear { breathing = tabActive && !reduceMotion }
        .onChange(of: tabActive) { _, active in
            breathing = active && !reduceMotion
        }
        .onChange(of: store.completionCount) { _, _ in
            celebrate()
        }
    }

    private var modeSwitcher: some View {
        HStack(spacing: 0) {
            ForEach(TimerMode.allCases) { mode in
                let selected = store.state.timer.mode == mode
                Button {
                    store.setMode(mode)
                } label: {
                    Text(mode.title)
                        .font(LumiTheme.font(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(selected ? Color.primary : LumiTheme.secondaryLabel)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(LumiTheme.card)
                                    .shadow(color: .black.opacity(0.08), radius: 5, y: 2)
                                    .matchedGeometryEffect(id: "focus-mode", in: modeSpace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(store.state.timer.running)
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(LumiTheme.raised.opacity(0.82)))
        .opacity(store.state.timer.running ? 0.55 : 1)
        .animation(reduceMotion ? nil : .snappy(duration: 0.28, extraBounce: 0.02), value: store.state.timer.mode)
    }

    private func cycleDots(mode: TimerMode, timer: TimerState) -> some View {
        let count = store.state.settings.cycles
        return HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index < timer.cycleDone ? mode.colors[0] : LumiTheme.ringTrack)
                    .frame(width: index < timer.cycleDone ? 14 : 6, height: 6)
                    .animation(reduceMotion ? nil : .snappy(duration: 0.28, extraBounce: 0.02), value: timer.cycleDone)
            }
            Text(L10nFormat("已完成 %lld 个专注", timer.cycleDone))
                .font(LumiTheme.font(size: 10, weight: .medium))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .padding(.leading, 3)
        }
        .frame(maxWidth: .infinity)
    }

    private func celebrate() {
        guard !reduceMotion else { return }
        withAnimation(.spring(response: 0.28, dampingFraction: 0.5)) { celebrated = true }
        Task {
            try? await Task.sleep(nanoseconds: 650_000_000)
            withAnimation(.easeOut(duration: 0.35)) { celebrated = false }
        }
    }
}

struct FocusStatsCard: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct DayBar: Identifiable {
        let id: Int
        let label: String
        let minutes: Int
        let isToday: Bool
    }

    var body: some View {
        let bars = weekBars()
        let maximum = max(1, bars.map(\.minutes).max() ?? 1)
        let todayMinutes = bars.last?.minutes ?? 0
        let weekMinutes = bars.reduce(0) { $0 + $1.minutes }

        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("专注记录")
                    .font(LumiTheme.font(size: 20, weight: .bold, design: .rounded))
                Spacer()
                Text("近 7 天")
                    .font(LumiTheme.font(size: 11, weight: .medium))
                    .foregroundStyle(LumiTheme.secondaryLabel)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(todayMinutes)")
                    .font(LumiTheme.font(size: 32, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("今日专注（分钟）")
                    .font(LumiTheme.font(size: 11))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                Spacer(minLength: 4)
                Text(L10nFormat("本周 %lld 分钟", weekMinutes))
                    .font(LumiTheme.font(size: 11, weight: .semibold))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .monospacedDigit()
            }
            HStack(alignment: .bottom, spacing: 7) {
                ForEach(bars) { bar in
                    VStack(spacing: 5) {
                        Text("\(bar.minutes)")
                            .font(LumiTheme.font(size: 9, weight: .medium))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                            .monospacedDigit()
                            .opacity(bar.minutes > 0 ? 1 : 0)
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: bar.isToday
                                        ? [LumiTheme.accent, LumiTheme.accentWarm]
                                        : [LumiTheme.accent.opacity(0.36), LumiTheme.accentWarm.opacity(0.36)],
                                    startPoint: .top, endPoint: .bottom
                                )
                            )
                            .frame(width: 16, height: max(5, CGFloat(bar.minutes) / CGFloat(maximum) * 56))
                            .animation(reduceMotion ? nil : .smooth(duration: 0.36), value: bar.minutes)
                        Text(bar.label)
                            .font(LumiTheme.font(size: 10, weight: bar.isToday ? .bold : .medium, design: .rounded))
                            .foregroundStyle(bar.isToday ? LumiTheme.accentForeground : LumiTheme.secondaryLabel)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 92, alignment: .bottom)
        }
        .lumiCard(corner: 24, padding: 18)
    }

    private func weekBars() -> [DayBar] {
        var result: [DayBar] = []
        let cal = LumiLogic.calendar
        for offset in stride(from: 6, through: 0, by: -1) {
            let date = cal.date(byAdding: .day, value: -offset, to: store.now) ?? store.now
            let key = LumiLogic.dateKey(date)
            let minutes = Int((store.state.stats[key]?.focusSeconds ?? 0) / 60)
            result.append(DayBar(id: offset, label: offset == 0 ? L10n("今天") : LumiLogic.shortWeekday(date), minutes: minutes, isToday: offset == 0))
        }
        return result
    }
}

struct FocusSettingsCard: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let settings = store.state.settings
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("专注与休息", systemImage: "slider.horizontal.3")
                    .font(LumiTheme.font(size: 16, weight: .semibold, design: .rounded))
                Spacer()
                Button("恢复默认") {
                    store.resetDurations()
                }
                .font(LumiTheme.font(size: 11, weight: .semibold))
                .foregroundStyle(LumiTheme.accentForeground)
                .buttonStyle(LumiPressStyle())
            }

            durationRow("专注", value: settings.focusMinutes, unit: "分钟", kind: .focus, minimum: 1, maximum: 120)
            durationRow("短休", value: settings.shortMinutes, unit: "分钟", kind: .short, minimum: 1, maximum: 60)
            durationRow("长休", value: settings.longMinutes, unit: "分钟", kind: .long, minimum: 1, maximum: 120)
            durationRow("长休间隔", value: settings.cycles, unit: "轮", kind: .cycles, minimum: 2, maximum: 8)

            Divider().overlay(LumiTheme.stroke)

            toggleRow("自动开始下一段", subtitle: "一段结束后，自动进入下一段专注或休息。", isOn: settings.autoNext, key: .autoNext)
            Divider().overlay(LumiTheme.stroke)
            toggleRow("完成提示音", subtitle: "专注或休息结束时播放一段轻柔提示音。", isOn: settings.sound, key: .sound)
            Divider().overlay(LumiTheme.stroke)
            toggleRow("完成通知", subtitle: "App 在后台时，也会按时提醒你。", isOn: settings.notifications, key: .notifications)

            Text("时长会在下一轮生效；计时进行中，可以先暂停或重置再调整。")
                .font(LumiTheme.font(size: 10.5))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .lumiCard(corner: 24, padding: 18)
    }

    private func durationRow(_ title: String, value: Int, unit: String, kind: DurationAdjustment, minimum: Int, maximum: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(L10n(title))
                    .font(LumiTheme.font(size: 14, weight: .medium))
                Spacer(minLength: 6)
                Button {
                    store.adjustDuration(kind, by: -1)
                } label: {
                    Image(systemName: "minus")
                        .font(LumiTheme.font(size: 11, weight: .bold))
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(LumiTheme.raised.opacity(0.86)))
                }
                .buttonStyle(LumiPressStyle(scale: 0.9))
                .disabled(value <= minimum)
                .opacity(value <= minimum ? 0.35 : 1)
                .accessibilityLabel(L10nFormat("减少%@", L10n(title)))

                Text("\(value)")
                    .font(LumiTheme.font(size: 15, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .frame(minWidth: 30)
                    .contentTransition(.numericText(countsDown: false))

                Text(L10n(unit))
                    .font(LumiTheme.font(size: 11))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .frame(width: 28, alignment: .leading)

                Button {
                    store.adjustDuration(kind, by: 1)
                } label: {
                    Image(systemName: "plus")
                        .font(LumiTheme.font(size: 11, weight: .bold))
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(LumiTheme.raised.opacity(0.86)))
                }
                .buttonStyle(LumiPressStyle(scale: 0.9))
                .disabled(value >= maximum)
                .opacity(value >= maximum ? 0.35 : 1)
                .accessibilityLabel(L10nFormat("增加%@", L10n(title)))
            }

            if let choices = durationPresets(for: kind) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(choices, id: \.self) { choice in
                            let selected = choice == value
                            Button {
                                store.setDuration(kind, to: choice)
                            } label: {
                                Text("\(choice) \(L10n(unit))")
                                    .font(LumiTheme.font(size: 11, weight: .semibold, design: .rounded))
                                    .foregroundStyle(selected ? Color.white : LumiTheme.secondaryLabel)
                                    .padding(.horizontal, 10)
                                    .frame(minHeight: 30)
                                    .background(Capsule().fill(selected ? LumiTheme.accentSolid : LumiTheme.raised.opacity(0.8)))
                            }
                            .buttonStyle(LumiPressStyle(scale: 0.94))
                            .accessibilityLabel(L10nFormat("%@设为 %lld %@", L10n(title), choice, L10n(unit)))
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: value)
            }
        }
    }

    /// One tap for the lengths people choose most; the fine ± controls remain
    /// available for any value in between. This replaces dozens of taps when
    /// moving from, for example, 25 to 90 minutes.
    private func durationPresets(for kind: DurationAdjustment) -> [Int]? {
        switch kind {
        case .focus: return [15, 25, 45, 60, 90, 120]
        case .short: return [5, 10, 15, 20, 30]
        case .long: return [10, 15, 20, 30, 45, 60]
        case .cycles: return [2, 3, 4, 6, 8]
        }
    }

    private func toggleRow(_ title: String, subtitle: String, isOn: Bool, key: LumiToggle) -> some View {
        Toggle(isOn: Binding(
            get: { isOn },
            set: { _ in store.toggle(key) }
        )) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n(title))
                    .font(LumiTheme.font(size: 14, weight: .medium))
                Text(L10n(subtitle))
                    .font(LumiTheme.font(size: 10.5))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(LumiTheme.accent)
    }
}
