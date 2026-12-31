import SwiftUI

struct TodayView: View {
    @EnvironmentObject private var store: LumiStore
    @State private var editorRoute: EventEditorRoute?
    @State private var showingFeaturedPicker = false
    @State private var showTools = false
    @State private var showTodos = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                TodayGreeting()
                NowCard()
                featuredHero
                quickLinks
                TodoSummaryCard(onOpen: { showTodos = true })
                CheerBanner()
                QuoteCard()
                HotTopicsCard()
                MiniFocusCard()
                DaysCompactCard(events: Array(store.otherUpcoming.prefix(4))) { event in
                    editorRoute = .edit(event)
                }
                StickyNoteCard(onComposingChange: { composing in
                    guard composing else { return }
                    // The inline note composer is the last card above the
                    // floating tab bar. When the keyboard opens, its safe-area
                    // inset shrinks the viewport and the new field can sit
                    // behind the keyboard with no visible input at all.
                    // Bring the field into the middle of the visible area once
                    // the keyboard inset has settled.
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 320_000_000)
                        if reduceMotion {
                            proxy.scrollTo("today-daily-note-composer", anchor: .center)
                        } else {
                            withAnimation(.easeOut(duration: 0.22)) {
                                proxy.scrollTo("today-daily-note-composer", anchor: .center)
                            }
                        }
                    }
                })
                RomanceCard()
            }
            .padding(.horizontal, 20)
            .padding(.top, 4)
        .padding(.bottom, LumiLayout.tabContentBottomClearance)
        }
        .lumiScrollMemory("today")
        .scrollDismissesKeyboard(.interactively)
        .lumiScrollClock()
        .task { store.startHotLoadIfNeeded() }
        .refreshable { await store.refreshHot(manual: false) }
        .sheet(item: $editorRoute) { route in
            EventEditorSheet(route: route)
                .environmentObject(store)
        }
        .sheet(isPresented: $showingFeaturedPicker) {
            FeaturedPickerSheet()
                .environmentObject(store)
        }
        .sheet(isPresented: $showTools) {
            ToolsSheet()
                .environmentObject(store)
        }
        .sheet(isPresented: $showTodos) {
            NavigationStack {
                TodoListView(autofocusComposer: true)
                    .environmentObject(store)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            LumiToolbarAction(title: "关闭", symbol: "xmark", kind: .neutral) { showTodos = false }
                        }
                    }
            }
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(32)
        }
        }
    }

    @ViewBuilder private var featuredHero: some View {
        if let event = store.featuredEvent {
            HeroCard(
                event: event,
                onPick: { showingFeaturedPicker = true },
                onEdit: { editorRoute = .edit(event) }
            )
        } else {
            EmptyHeroCard(
                hasEvents: !store.state.events.isEmpty,
                onPick: { showingFeaturedPicker = true },
                onCreate: { editorRoute = .create(.countdown) }
            )
        }
    }

    private var quickLinks: some View {
        HStack(spacing: 10) {
            quickLink(title: "更多小工具", accessibility: "打开更多小工具", symbol: "square.grid.2x2.fill", tinted: false) {
                if store.state.settings.haptics { LumiFeedback.tap() }
                showTools = true
            }
            quickLink(title: "照片时间轴", accessibility: "打开照片时间轴", symbol: "photo.on.rectangle.angled", tinted: true) {
                store.select(.timeline)
            }
        }
    }

    private func quickLink(title: String, accessibility: String, symbol: String, tinted: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(LumiTheme.font(size: 13, weight: .semibold))
                    .foregroundStyle(tinted ? Color.white : LumiTheme.accentForeground)
                    .frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(tinted ? LumiTheme.accentSolid : LumiTheme.accent.opacity(0.12)))
                Text(L10n(title))
                    .font(LumiTheme.font(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(LumiTheme.font(size: 9, weight: .bold))
                    .foregroundStyle(LumiTheme.tertiaryLabel)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(tinted ? LumiTheme.accent.opacity(0.075) : LumiTheme.card.opacity(0.86)))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(tinted ? LumiTheme.accent.opacity(0.22) : LumiTheme.stroke, lineWidth: 0.8))
        }
        .buttonStyle(LumiPressStyle(scale: 0.985))
        .accessibilityLabel(L10n(accessibility))
    }
}

private struct TodayGreeting: View {
    @EnvironmentObject private var store: LumiStore

    var body: some View {
        // Greeting only needs minute-level freshness, not the live seconds feed.
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let date = context.date.addingTimeInterval(store.state.online.clockOffset)
            VStack(alignment: .leading, spacing: 4) {
                Text(LumiLogic.greeting(date))
                    .font(LumiTheme.font(size: 28, weight: .bold, design: .rounded))
                    .tracking(-0.65)
                    .foregroundStyle(.primary)
                HStack(spacing: 5) {
                    LiveDot()
                    Text(LumiLogic.cnDate(date, includeYear: true, includeWeekday: true))
                        .font(LumiTheme.font(size: 11, weight: .semibold, design: .rounded))
                        .tracking(0.15)
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 2)
    }
}

// MARK: - Current time

struct NowCard: View {
    @EnvironmentObject private var store: LumiStore
    @EnvironmentObject private var clock: LumiClock
    @Environment(\.lumiTabActive) private var tabActive
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0, paused: !tabActive || clock.isCovered)) { timeline in
            clockContent(timeline.date.addingTimeInterval(store.state.online.clockOffset))
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .background { clockBackdrop }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
        .shadow(color: LumiTheme.accent.opacity(scheme == .dark ? 0.10 : 0.12), radius: 20, x: 0, y: 10)
    }

    private var clockBackdrop: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 28, style: .continuous).fill(LumiTheme.card)
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            LumiTheme.accent.opacity(scheme == .dark ? 0.20 : 0.11),
                            LumiTheme.accentWarm.opacity(scheme == .dark ? 0.06 : 0.035),
                            Color.clear,
                        ],
                        startPoint: .topTrailing,
                        endPoint: .bottomLeading
                    )
                )
        }
    }

    private func clockContent(_ date: Date) -> some View {
        let cal = LumiLogic.calendar
        let start = cal.startOfDay(for: date)
        let end = cal.date(byAdding: .day, value: 1, to: start) ?? date
        let fraction = min(1, max(0, date.timeIntervalSince(start) / max(1, end.timeIntervalSince(start))))
        let second = cal.component(.second, from: date)
        let minute = cal.component(.minute, from: date)
        let hm = String(format: "%02d:%02d", cal.component(.hour, from: date), minute)

        return VStack(alignment: .leading, spacing: 11) {
            HStack {
                HStack(spacing: 6) {
                    Circle().fill(LumiTheme.accentSolid).frame(width: 5, height: 5)
                    Text("此刻")
                        .font(LumiTheme.font(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
                Spacer(minLength: 4)
                Button {
                    Task { await store.syncClock() }
                } label: {
                    HStack(spacing: 4) {
                        if store.isTimeSyncing {
                            ProgressView().controlSize(.mini).tint(LumiTheme.accent)
                        } else {
                            Image(systemName: "arrow.triangle.2.circlepath")
                        }
                        Text(L10n(store.isTimeSyncing ? "校时中" : "联网校时"))
                    }
                    .font(LumiTheme.font(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(LumiTheme.accentForeground)
                    .padding(.horizontal, 11)
                    .frame(height: 34)
                    .background(Capsule().fill(LumiTheme.accent.opacity(scheme == .dark ? 0.15 : 0.09)))
                    .frame(minHeight: 44)
                }
                .buttonStyle(LumiPressStyle())
                .disabled(store.isTimeSyncing)
                .accessibilityLabel("联网校时")
            }

            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        Text(hm)
                            .font(LumiTheme.font(size: 52, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .animation(reduceMotion ? nil : LumiMotion.numeric, value: hm)
                            .lineLimit(1)
                            .minimumScaleFactor(0.76)
                        Text(String(format: ":%02d", second))
                            .font(LumiTheme.font(size: 16, weight: .semibold, design: .rounded))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.72)
                            .fixedSize(horizontal: true, vertical: false)
                            .frame(minWidth: 40, alignment: .leading)
                            .contentTransition(.numericText(countsDown: false))
                            .animation(reduceMotion ? nil : LumiMotion.numericFast, value: second)
                    }
                    Text(LumiLogic.cnDate(date, includeYear: false, includeWeekday: true))
                        .font(LumiTheme.font(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                    Text(clockNote)
                        .font(LumiTheme.font(size: 9.5, weight: .medium))
                        .foregroundStyle(LumiTheme.tertiaryLabel)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                }
                .layoutPriority(1)
                Spacer(minLength: 0)
                AnalogClock(date: date, paused: !tabActive || clock.isCovered, size: 88)
            }

            HStack(spacing: 8) {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(LumiTheme.ringTrack)
                        Capsule()
                            .fill(LinearGradient(colors: [LumiTheme.accent, LumiTheme.accentWarm], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(4, proxy.size.width * fraction))
                    }
                }
                .frame(height: 3)
                Text("\(Int(fraction * 100))%")
                    .font(LumiTheme.font(size: 10, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .frame(width: 30, alignment: .trailing)
            }
        }
    }

    private var clockNote: String {
        guard store.state.online.clockSyncedAt != nil else { return L10n("直接使用手机系统时间 · 点联网核对") }
        let offset = store.state.online.clockOffset
        let sign = offset >= 0 ? "+" : "−"
        let offText = sign + String(format: "%.2f", abs(offset)) + " 秒"
        let uncertainty = max(0.01, store.state.online.clockUncertainty ?? 0)
        let errorText = "±" + String(format: "%.2f", uncertainty) + " 秒"
        if abs(offset) < 0.05 {
            return L10nFormat("系统时间与网络一致 · 误差约 %@", errorText)
        }
        return L10nFormat("系统偏差 %@ · 已校正 · 误差约 %@", offText, errorText)
    }
}

struct AnalogClock: View {
    let date: Date
    var paused: Bool = false
    var size: CGFloat = 64
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Frame-synchronised sweep. This is a tiny Canvas, so 60 fps is cheap
        // once the expensive app work is off the main actor. A 1 fps redraw
        // made the second hand visibly jump; 24 fps was still not fluid.
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: reduceMotion || paused)) { timeline in
            let shown = (reduceMotion || paused) ? date : timeline.date
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = min(size.width, size.height) / 2
                let bounds = CGRect(x: 0, y: 0, width: size.width, height: size.height)
                let face = Path(ellipseIn: bounds.insetBy(dx: 0.6, dy: 0.6))
                context.fill(
                    face,
                    with: .linearGradient(
                        Gradient(colors: [LumiTheme.card, LumiTheme.raised.opacity(0.92)]),
                        startPoint: CGPoint(x: size.width * 0.16, y: 0),
                        endPoint: CGPoint(x: size.width * 0.9, y: size.height)
                    )
                )
                // A quiet top-left glint gives the face the depth of a small
                // glass dial without adding another moving layer.
                context.fill(
                    face,
                    with: .linearGradient(
                        Gradient(colors: [Color.white.opacity(0.24), Color.clear]),
                        startPoint: CGPoint(x: size.width * 0.2, y: 0),
                        endPoint: CGPoint(x: size.width * 0.7, y: size.height * 0.72)
                    )
                )
                context.stroke(
                    Path(ellipseIn: bounds.insetBy(dx: 0.5, dy: 0.5)),
                    with: .color(LumiTheme.strokeStrong),
                    lineWidth: 1.05
                )
                context.stroke(
                    Path(ellipseIn: bounds.insetBy(dx: 3.4, dy: 3.4)),
                    with: .color(LumiTheme.stroke.opacity(0.55)),
                    lineWidth: 0.65
                )
                for index in 0..<12 {
                    let angle = Double(index) * 30.0 * .pi / 180
                    let outer = radius * 0.87
                    let inner = radius * (index % 3 == 0 ? 0.73 : 0.79)
                    var tick = Path()
                    tick.move(to: CGPoint(x: center.x + CGFloat(sin(angle)) * inner, y: center.y - CGFloat(cos(angle)) * inner))
                    tick.addLine(to: CGPoint(x: center.x + CGFloat(sin(angle)) * outer, y: center.y - CGFloat(cos(angle)) * outer))
                    context.stroke(
                        tick,
                        with: .color(LumiTheme.secondaryLabel.opacity(index % 3 == 0 ? 0.58 : 0.24)),
                        style: StrokeStyle(lineWidth: index % 3 == 0 ? 1.65 : 1.05, lineCap: .round)
                    )
                }
                let calendar = LumiLogic.calendar
                let parts = calendar.dateComponents([.hour, .minute, .second, .nanosecond], from: shown)
                let secondValue = Double(parts.second ?? 0) + Double(parts.nanosecond ?? 0) / 1_000_000_000
                let minuteValue = Double(parts.minute ?? 0) + secondValue / 60
                let hourValue = Double((parts.hour ?? 0) % 12) + minuteValue / 60
                if !reduceMotion, secondValue > 0.05 {
                    // A fine progress arc turns the tiny dial into a live
                    // seconds indicator; it is one stroked path, not a blur.
                    var progress = Path()
                    progress.addArc(
                        center: center,
                        radius: radius - 2.7,
                        startAngle: .degrees(-90),
                        endAngle: .degrees(-90 + secondValue * 6),
                        clockwise: false
                    )
                    context.stroke(
                        progress,
                        with: .color(LumiTheme.accent.opacity(0.3)),
                        style: StrokeStyle(lineWidth: 1.3, lineCap: .round)
                    )
                }
                strokeHand(
                    in: &context,
                    center: center,
                    angle: hourValue * 30,
                    length: radius * 0.46,
                    tail: radius * 0.08,
                    width: 2.8,
                    color: Color.primary
                )
                strokeHand(
                    in: &context,
                    center: center,
                    angle: minuteValue * 6,
                    length: radius * 0.68,
                    tail: radius * 0.1,
                    width: 2.0,
                    color: Color.primary.opacity(0.88)
                )
                if !reduceMotion {
                    strokeHand(
                        in: &context,
                        center: center,
                        angle: secondValue * 6,
                        length: radius * 0.74,
                        tail: radius * 0.18,
                        width: 1.25,
                        color: LumiTheme.accent
                    )
                    let radians = secondValue * 6 * .pi / 180
                    let counter = CGPoint(
                        x: center.x - CGFloat(sin(radians)) * radius * 0.2,
                        y: center.y + CGFloat(cos(radians)) * radius * 0.2
                    )
                    let counterRect = CGRect(x: counter.x - 1.6, y: counter.y - 1.6, width: 3.2, height: 3.2)
                    context.fill(Path(ellipseIn: counterRect), with: .color(LumiTheme.accent))
                }
                let dot = CGRect(x: center.x - 3.2, y: center.y - 3.2, width: 6.4, height: 6.4)
                context.fill(Path(ellipseIn: dot), with: .color(LumiTheme.accent))
                let pin = CGRect(x: center.x - 1.25, y: center.y - 1.25, width: 2.5, height: 2.5)
                context.fill(Path(ellipseIn: pin), with: .color(LumiTheme.card.opacity(0.96)))
            }
            .drawingGroup()
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func strokeHand(
        in context: inout GraphicsContext,
        center: CGPoint,
        angle: Double,
        length: CGFloat,
        tail: CGFloat,
        width: CGFloat,
        color: Color
    ) {
        let radians = angle * .pi / 180
        let direction = CGPoint(x: sin(radians), y: -cos(radians))
        var path = Path()
        path.move(to: CGPoint(x: center.x - direction.x * tail, y: center.y - direction.y * tail))
        path.addLine(to: CGPoint(x: center.x + direction.x * length, y: center.y + direction.y * length))
        context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }
}

// MARK: - Encouragement

struct CheerBanner: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // The encouragement changes every 16 seconds, not every second. A
        // dedicated periodic timeline keeps this row from re-evaluating with
        // the live seconds clock while still rotating on the original cadence.
        TimelineView(.periodic(from: .now, by: 16)) { context in
            content(at: context.date.addingTimeInterval(store.state.online.clockOffset))
        }
    }

    private func content(at date: Date) -> some View {
        let text = store.cheer(at: date)
        return HStack(spacing: 9) {
            Image(systemName: "sparkles")
                .font(LumiTheme.font(size: 14, weight: .semibold))
                .foregroundStyle(LumiTheme.accentForeground)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(LumiTheme.card.opacity(0.55)))
            Text("微光")
                .font(LumiTheme.font(size: 10, weight: .bold, design: .rounded))
                .tracking(1.1)
                .foregroundStyle(LumiTheme.secondaryLabel)
                .lineLimit(1)
            Text(text)
                .font(LumiTheme.font(size: 13.5, weight: .medium))
                .lineSpacing(2)
                .foregroundStyle(.primary.opacity(0.88))
                .fixedSize(horizontal: false, vertical: true)
                .id(text)
                .transition(.opacity.combined(with: .offset(y: 4)))
            Spacer(minLength: 0)
            Button {
                store.nextEncouragement()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(LumiTheme.font(size: 12, weight: .semibold))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(LumiPressStyle(scale: 0.86))
            .accessibilityLabel("换一句鼓励")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            LinearGradient(
                colors: [LumiTheme.accent.opacity(0.14), LumiTheme.accentWarm.opacity(0.12), Color(red: 0.50, green: 0.62, blue: 0.92).opacity(0.11)],
                startPoint: .leading, endPoint: .trailing
            ),
            in: RoundedRectangle(cornerRadius: 21, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
        .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: text)
    }
}

// MARK: - Hero

struct HeroCard: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let event: DayEvent
    @EnvironmentObject private var clock: LumiClock
    let onPick: () -> Void
    let onEdit: () -> Void

    private var moment: Moment { LumiLogic.moment(for: event, at: clock.now) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: event.kind.symbol).font(LumiTheme.font(size: 11, weight: .semibold))
                    Text(event.kind.title + (event.isSample ? L10n(" · 示例") : ""))
                        .font(LumiTheme.font(size: 11, weight: .semibold, design: .rounded))
                }
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(Capsule().fill(Color.white.opacity(scheme == .dark ? 0.12 : 0.38)))
                Spacer()
                Button(action: onPick) {
                    HStack(spacing: 5) {
                        Image(systemName: "shuffle").font(LumiTheme.font(size: 11, weight: .semibold))
                        Text("切换主卡").font(LumiTheme.font(size: 11, weight: .semibold, design: .rounded))
                    }
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 11)
                    .frame(minHeight: 28)
                    .background(Capsule().fill(Color.white.opacity(scheme == .dark ? 0.12 : 0.38)))
                }
                .buttonStyle(LumiPressStyle())
                .accessibilityLabel("切换首页主卡")
            }
            .zIndex(1)

            Text(eyebrow)
                .font(LumiTheme.font(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .padding(.top, 15)
            Text(event.title)
                .font(LumiTheme.font(size: 29, weight: .bold, design: .rounded))
                .tracking(-0.8)
                .lineLimit(2)
                .minimumScaleFactor(0.82)
                .padding(.top, 3)

            Spacer(minLength: 18)

            if moment.state == .anniversaryToday {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("今天")
                        .font(LumiTheme.font(size: 68, weight: .bold, design: .rounded))
                        .tracking(-2)
                    if moment.years > 0 {
                        Text(L10nFormat("第 %lld 周年", moment.years))
                            .font(LumiTheme.font(size: 19, weight: .semibold, design: .rounded))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                    }
                }
            } else if showsNumber {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(prefix)
                        .font(LumiTheme.font(size: 17, weight: .semibold, design: .rounded))
                    Text("\(displayDays)")
                        .font(LumiTheme.font(size: 88, weight: .bold, design: .rounded))
                        .tracking(-2)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .contentTransition(.numericText(countsDown: !isElapsedAnniversary))
                        .animation(reduceMotion ? nil : LumiMotion.numeric, value: displayDays)
                    Text("天")
                        .font(LumiTheme.font(size: 17, weight: .semibold, design: .rounded))
                }
                if isElapsedAnniversary {
                    Text(nextAnniversaryLine)
                        .font(LumiTheme.font(size: 12, weight: .medium))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                        .padding(.top, 5)
                } else {
                    preciseRow
                        .padding(.top, 7)
                }
            } else {
                Text(prefix)
                    .font(LumiTheme.font(size: 52, weight: .bold, design: .rounded))
                    .tracking(-1)
                if moment.state != .anniversaryToday {
                    preciseRow.padding(.top, 7)
                }
            }

            if !event.note.isEmpty {
                Text(event.note)
                    .font(LumiTheme.font(size: 13))
                    .lineLimit(2)
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .padding(.top, 10)
            }

            HStack(spacing: 10) {
                Label(dateText, systemImage: "calendar")
                    .font(LumiTheme.font(size: 11, weight: .medium))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                Spacer(minLength: 6)
                Button(action: onEdit) {
                    HStack(spacing: 5) {
                        Image(systemName: "square.and.pencil").font(LumiTheme.font(size: 11, weight: .semibold))
                        Text("调整日子").font(LumiTheme.font(size: 11, weight: .semibold, design: .rounded))
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(Capsule().fill(LumiTheme.card.opacity(scheme == .dark ? 0.62 : 0.72)))
                    .overlay(Capsule().strokeBorder(LumiTheme.stroke, lineWidth: 0.7))
                }
                .buttonStyle(LumiPressStyle())
            }
            .padding(.top, 14)
        }
        .padding(21)
        .frame(maxWidth: .infinity, minHeight: 350, alignment: .topLeading)
        .background { heroBackdrop }
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(Color.white.opacity(scheme == .dark ? 0.12 : 0.55), lineWidth: 0.8))
        .shadow(color: event.primaryColor.opacity(scheme == .dark ? 0.13 : 0.19), radius: 22, x: 0, y: 12)
    }

    private var heroBackdrop: some View {
        RoundedRectangle(cornerRadius: 30, style: .continuous)
            .fill(LumiTheme.card)
            .overlay(
                RoundedRectangle(cornerRadius: 30, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                event.primaryColor.opacity(scheme == .dark ? 0.34 : 0.26),
                                event.secondaryColor.opacity(scheme == .dark ? 0.20 : 0.18),
                                Color.clear,
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            )
    }

    private var eyebrow: String {
        if event.kind == .anniversary {
            switch moment.state {
            case .anniversaryToday: return L10n("今天，值得好好纪念")
            case .anniversaryNotStarted: return L10n("一个尚未开始的故事")
            default: return L10n("一起走过的日子")
            }
        }
        return L10n(moment.state == .passed ? "已经抵达的日子" : "下一件值得期待的事")
    }

    private var prefix: String {
        switch moment.state {
        case .passed: return L10n(moment.days > 0 ? "已过" : "已抵达")
        case .anniversaryToday: return L10n("今天")
        case .anniversary: return L10n("已经")
        default: return L10n(moment.days > 0 ? "还有" : "就在眼前")
        }
    }

    private var isElapsedAnniversary: Bool {
        event.kind == .anniversary && moment.state == .anniversary
    }

    private var displayDays: Int {
        isElapsedAnniversary ? moment.elapsedDays : moment.days
    }

    private var nextAnniversaryLine: String {
        if moment.years > 0 {
            return L10nFormat("距离 %lld 周年，还有 %lld 天", moment.years, moment.days)
        }
        return L10nFormat("距离第一个纪念日，还有 %lld 天", moment.days)
    }

    private var showsNumber: Bool {
        if isElapsedAnniversary { return true }
        return moment.state != .anniversaryToday && (moment.days > 0 || moment.state == .passed)
    }

    private var dateText: String {
        if event.kind == .anniversary {
            let start = LumiLogic.cnDate(event.date, includeYear: true, includeWeekday: true)
            if moment.state == .anniversaryNotStarted { return start }
            return L10nFormat("始于 %@", start)
        }
        return LumiLogic.cnDate(moment.targetDate, includeYear: true, includeWeekday: true)
    }

    private var preciseRow: some View {
        HStack(alignment: .top, spacing: 14) {
            timePart(moment.hours, "时")
            timePart(moment.minutes, "分")
            timePart(moment.seconds, "秒")
        }
    }

    private func timePart(_ value: Int, _ unit: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(String(format: "%02d", value))
                .font(LumiTheme.font(size: 13, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText(countsDown: true))
            Text(L10n(unit))
                .font(LumiTheme.font(size: 10, weight: .medium))
                .foregroundStyle(LumiTheme.secondaryLabel)
        }
        .animation(reduceMotion ? nil : LumiMotion.numeric, value: value)
    }
}

struct SunOrb: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var size: CGFloat = 88
    @State private var floating = false

    var body: some View {
        Circle()
            .fill(
                RadialGradient(
                    colors: [Color(red: 1.0, green: 0.89, blue: 0.74), Color(red: 0.99, green: 0.69, blue: 0.60), Color(red: 0.94, green: 0.44, blue: 0.54)],
                    center: UnitPoint(x: 0.36, y: 0.30), startRadius: 2, endRadius: size * 0.62
                )
            )
            .frame(width: size, height: size)
            .overlay(Circle().stroke(Color.white.opacity(0.42), lineWidth: 1))
            .shadow(color: Color(red: 0.98, green: 0.62, blue: 0.56).opacity(0.46), radius: 28, x: 0, y: 12)
            .scaleEffect(floating ? 1.035 : 0.975)
            .offset(y: floating ? -5 : 2)
            .animation(reduceMotion ? nil : Animation.easeInOut(duration: 5.6).repeatForever(autoreverses: true), value: floating)
            .onAppear { floating = !reduceMotion }
            .accessibilityHidden(true)
    }
}

struct EmptyHeroCard: View {
    let hasEvents: Bool
    let onPick: () -> Void
    let onCreate: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                Text("下一件值得期待的事")
            }
            .font(LumiTheme.font(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(LumiTheme.secondaryLabel)
            Text(L10n(hasEvents ? "挑一个日子，放在最显眼的地方。" : "把想记住的日子，都放进拾光。"))
                .font(LumiTheme.font(size: 26, weight: .bold, design: .rounded))
                .tracking(-0.6)
                .fixedSize(horizontal: false, vertical: true)
            Text(L10n(hasEvents ? "倒数日和纪念日都可以成为首页主卡，随时可以换回来。" : "记下一个期待，或一个舍不得忘记的瞬间。从今天开始，让日子有形状。"))
                .font(LumiTheme.font(size: 13))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button(action: hasEvents ? onPick : onCreate) {
                    Label(L10n(hasEvents ? "挑选主卡" : "记下第一个日子"), systemImage: hasEvents ? "shuffle" : "plus")
                }
                .buttonStyle(LumiPrimaryButtonStyle())
            }
            .padding(.top, 4)
        }
        .padding(22)
        .frame(maxWidth: .infinity, minHeight: 250, alignment: .topLeading)
        .background(
            LinearGradient(colors: [LumiTheme.accent.opacity(0.20), LumiTheme.accentWarm.opacity(0.18), Color(red: 0.50, green: 0.62, blue: 0.92).opacity(0.16)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 30, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
    }
}

// MARK: - Quote

struct QuoteCard: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let online = store.state.online.quote
        let text = online?.text ?? store.localQuote
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 6) {
                Image(systemName: online == nil ? "quote.opening" : "globe")
                    .font(LumiTheme.font(size: 13, weight: .semibold))
                    .foregroundStyle(LumiTheme.accentForeground)
                Text(L10n(online == nil ? "今日一句" : "联网拾句"))
                    .font(LumiTheme.font(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                Spacer()
                Button {
                    Task { await store.loadOnlineQuote() }
                } label: {
                    HStack(spacing: 4) {
                        if store.isQuoteLoading {
                            ProgressView().controlSize(.mini).tint(LumiTheme.accent)
                        } else {
                            Image(systemName: "globe")
                        }
                        Text(L10n(store.isQuoteLoading ? "正在联网" : "联网拾句"))
                    }
                    .font(LumiTheme.font(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .padding(.horizontal, 9)
                    .frame(height: 25)
                    .background(Capsule().fill(LumiTheme.card.opacity(scheme == .dark ? 0.55 : 0.72)))
                }
                .buttonStyle(LumiPressStyle())
                .disabled(store.isQuoteLoading)
                .accessibilityLabel("联网拾一句诗")

                Button {
                    store.nextQuote()
                    if store.state.settings.haptics { LumiFeedback.tap() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(LumiTheme.font(size: 13, weight: .semibold))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(LumiPressStyle(scale: 0.86))
                .accessibilityLabel("换一句")
            }
            Text("“\(text)”")
                .font(LumiTheme.font(size: 22, weight: .semibold, design: .serif))
                .lineSpacing(6)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .id(text)
                .transition(.opacity)
            if let online {
                HStack(spacing: 6) {
                    if !online.author.isEmpty {
                        Text(online.author)
                    }
                    if !online.source.isEmpty {
                        Text("《\(online.source)》")
                    }
                    Spacer(minLength: 4)
                    Label("via \(online.origin)", systemImage: "globe")
                        .font(LumiTheme.font(size: 9, weight: .medium))
                }
                .font(LumiTheme.font(size: 11.5, weight: .medium))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .lineLimit(1)
            } else {
                HStack(spacing: 5) {
                    ForEach(0..<3, id: \.self) { index in
                        Circle().fill(LumiTheme.secondaryLabel.opacity(index == 0 ? 0.55 : 0.22)).frame(width: 4, height: 4)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lumiTintedCard([LumiTheme.accent, LumiTheme.accentWarm], corner: 24, padding: 18)
        .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: text)
    }
}

// MARK: - Hot topics

struct HotTopicsCard: View {
    @EnvironmentObject private var store: LumiStore

    var body: some View {
        if store.state.settings.hotEnabled {
            HotTopicsContent()
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 5) {
                    Image(systemName: "flame.fill")
                        .font(LumiTheme.font(size: 12, weight: .semibold))
                        .foregroundStyle(LumiTheme.accentForeground)
                    Text("今日热点")
                        .font(LumiTheme.font(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                    Spacer()
                }
                Text("想把今天的热点放进来吗？")
                    .font(LumiTheme.font(size: 20, weight: .bold, design: .rounded))
                    .tracking(-0.4)
                Text("默认关闭，不会主动联网。开启后每 30 分钟从 60s API 读取一次微博热搜或小红书热点，并过滤明显的负面词；只发送通用请求，不携带你的日子或专注记录。可随时在设置里关闭。")
                    .font(LumiTheme.font(size: 12))
                    .lineSpacing(2)
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    store.setHotEnabled(true)
                } label: {
                    Label(L10n(store.isHotLoading ? "正在开启…" : "开启今日热点"), systemImage: "globe")
                }
                .buttonStyle(LumiPrimaryButtonStyle())
                .disabled(store.isHotLoading)
            }
            .lumiCard(corner: 24, padding: 18)
        }
    }
}

struct HotTopicsContent: View {
    @EnvironmentObject private var store: LumiStore
    @State private var editorialShift = 0

    var body: some View {
        let hot = store.state.online.hot
        VStack(alignment: .leading, spacing: 10) {
            if (store.state.settings.hotFeed ?? .weibo) == .rednote {
                LumiEditorialBanner(shift: $editorialShift)
            }
            HStack(alignment: .bottom, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Image(systemName: "flame.fill")
                            .font(LumiTheme.font(size: 12, weight: .semibold))
                            .foregroundStyle(LumiTheme.accentForeground)
                        Text("今日热点")
                            .font(LumiTheme.font(size: 10.5, weight: .semibold, design: .rounded))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                        Text(LumiLogic.cnDate(store.now, includeYear: false, includeWeekday: true))
                            .font(LumiTheme.font(size: 9.5))
                            .foregroundStyle(LumiTheme.tertiaryLabel)
                    }
                    Text(L10n((store.state.settings.hotFeed ?? .weibo) == .rednote ? "小红书上的热门话题" : "此刻，大家都在关心什么"))
                        .font(LumiTheme.font(size: 20, weight: .bold, design: .rounded))
                        .tracking(-0.4)
                }
                Spacer(minLength: 4)
                Button {
                    Task { await store.refreshHot(manual: true) }
                } label: {
                    HStack(spacing: 4) {
                        if store.isHotLoading {
                            ProgressView().controlSize(.mini).tint(LumiTheme.accent)
                        } else {
                            Image(systemName: "arrow.clockwise")
                        }
                        Text(L10n(store.isHotLoading ? "刷新中" : "刷新"))
                    }
                    .font(LumiTheme.font(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(Capsule().fill(LumiTheme.raised.opacity(0.8)))
                }
                .buttonStyle(LumiPressStyle())
                .disabled(store.isHotLoading)
                .accessibilityLabel("刷新今日热点")
            }

            HStack(spacing: 8) {
                ForEach(LumiHotFeed.allCases) { feed in
                    let selected = (store.state.settings.hotFeed ?? .weibo) == feed
                    Button {
                        store.setHotFeed(feed)
                        if store.state.settings.haptics { LumiFeedback.selection() }
                    } label: {
                        Label(feed.title, systemImage: feed.symbol)
                            .font(LumiTheme.font(size: 11, weight: .semibold))
                            .foregroundStyle(selected ? Color.white : LumiTheme.secondaryLabel)
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                            .background(Capsule().fill(selected ? LumiTheme.accentSolid : LumiTheme.raised.opacity(0.8)))
                    }
                    .buttonStyle(LumiPressStyle(scale: 0.94))
                    .accessibilityLabel(L10nFormat("切换热点来源：%@%@", feed.title, selected ? L10n("，已选中") : ""))
                }
                Spacer(minLength: 0)
                Text("仅热点标题，点开看原帖")
                    .font(LumiTheme.font(size: 9.5))
                    .foregroundStyle(LumiTheme.tertiaryLabel)
            }

            if hot.isEmpty {
                if store.isHotLoading {
                    VStack(spacing: 9) {
                        ForEach(0..<4, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(LumiTheme.raised.opacity(0.75))
                                .frame(height: 31)
                        }
                        ProgressView("正在看看今天发生了什么…")
                            .font(LumiTheme.font(size: 11))
                            .tint(LumiTheme.accent)
                    }
                    .padding(.vertical, 4)
                } else {
                    HStack(spacing: 11) {
                        Image(systemName: "globe")
                            .font(LumiTheme.font(size: 19, weight: .medium))
                            .foregroundStyle(LumiTheme.accentForeground)
                            .frame(width: 42, height: 42)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(LumiTheme.accent.opacity(0.12)))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("今天的热点还在路上")
                                .font(LumiTheme.font(size: 13, weight: .semibold))
                            Text(L10n(store.hotError
                                 ? "暂时没连上热点服务，点右上角刷新再试一次；也可以先切到微博热搜。"
                                 : "联网后点一下刷新，就能看看此刻大家在关心什么。"))
                                .font(LumiTheme.font(size: 11))
                                .foregroundStyle(LumiTheme.secondaryLabel)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 5)
                }
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 295), spacing: 10)], alignment: .leading, spacing: 2) {
                    ForEach(Array(hot.prefix(8).enumerated()), id: \.element.id) { index, item in
                        HotRow(rank: index + 1, item: item)
                    }
                }
            }

            Divider().overlay(LumiTheme.stroke)
            HStack(spacing: 5) {
                Image(systemName: "clock")
                    .font(LumiTheme.font(size: 9.5))
                if let fetched = store.state.online.hotFetchedAt {
                    Text(L10nFormat("更新于 %@", LumiLogic.hmString(fetched)) + (store.hotError && !hot.isEmpty ? " · " + L10n("更新失败，显示上次内容") : "") + " · " + L10n("数据来自 60s API"))
                } else {
                    Text("等待联网 · 数据来自 60s API")
                }
                Spacer(minLength: 4)
                if !hot.isEmpty {
                    Text("点标题查看原话题")
                }
            }
            .font(LumiTheme.font(size: 9.5))
            .foregroundStyle(LumiTheme.secondaryLabel)
            .lineLimit(1)
            .minimumScaleFactor(0.72)
        }
        .lumiCard(corner: 24, padding: 18)
    }
}

/// A more considered, magazine-like note above the Xiaohongshu feed. The
/// short "微光" card on the home page stays casual; this one is intentionally
/// a little slower, like a line worth saving.
struct LumiEditorialBanner: View {
    @EnvironmentObject private var store: LumiStore
    @Binding var shift: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Rectangle()
                    .fill(LumiTheme.accent)
                    .frame(width: 18, height: 2)
                Text("LUMI EDIT · 今日灵感")
                    .font(LumiTheme.font(size: 9.5, weight: .bold, design: .rounded))
                    .tracking(1.6)
                    .foregroundStyle(LumiTheme.secondaryLabel)
                Spacer(minLength: 0)
                Button {
                    withAnimation(reduceMotion ? nil : LumiMotion.quick) { shift += 1 }
                    if store.state.settings.haptics { LumiFeedback.tap() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(LumiTheme.font(size: 11, weight: .semibold))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(LumiPressStyle(scale: 0.86))
                .accessibilityLabel("换一句今日灵感")
            }
            Text("写给今天的你")
                .font(LumiTheme.font(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(LumiTheme.accentForeground)
            Text(LumiLogic.editorial(at: store.now, shift: shift))
                .font(LumiTheme.font(size: 18, weight: .semibold, design: .rounded))
                .tracking(-0.2)
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
                .id(shift)
                .transition(.opacity.combined(with: .offset(y: 4)))
            HStack(spacing: 6) {
                Image(systemName: "quote.opening")
                    .font(LumiTheme.font(size: 9, weight: .bold))
                Text("把喜欢的句子，留给正在发光的你。")
                    .font(LumiTheme.font(size: 10.5, weight: .medium))
                    .lineLimit(2)
            }
            .foregroundStyle(LumiTheme.secondaryLabel)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(
                colors: [
                    LumiTheme.accent.opacity(0.19),
                    LumiTheme.accentWarm.opacity(0.10),
                    LumiTheme.card.opacity(0.72),
                ],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 22, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(LumiTheme.accent.opacity(0.18), lineWidth: 0.8))
        .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: shift)
    }
}

struct HotRow: View {
    let rank: Int
    let item: HotItem

    var body: some View {
        let content = HStack(spacing: 9) {
            Text("\(rank)")
                .font(LumiTheme.font(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(rank <= 3 ? LumiTheme.accentForeground : LumiTheme.secondaryLabel)
                .frame(width: 24, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(rank <= 3 ? LumiTheme.accent.opacity(0.16) : LumiTheme.raised.opacity(0.8))
                )
            Text(item.title)
                .font(LumiTheme.font(size: 12.5, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer(minLength: 4)
            if item.hot > 0 {
                Text(LumiLogic.hotCount(item.hot))
                    .font(LumiTheme.font(size: 9.5, weight: .medium))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 6)
        .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))

        if let url = URL(string: item.url), !item.url.isEmpty {
            Link(destination: url) { content }
                .buttonStyle(.plain)
        } else {
            content
        }
    }
}

// MARK: - Mini focus / days / romance

struct MiniFocusCard: View {
    @EnvironmentObject private var store: LumiStore
    @EnvironmentObject private var clock: LumiClock

    var body: some View {
        let mode = store.state.timer.mode
        let timer = store.state.timer
        let now = clock.now
        let remaining = store.currentRemaining(at: now)
        let progress = store.currentProgress(at: now)
        let paused = !timer.running && remaining < LumiLogic.duration(for: mode, settings: store.state.settings)
        HStack(spacing: 13) {
            ZStack {
                ProgressRing(progress: progress, colors: mode.colors, lineWidth: 5, glow: false)
                    .frame(width: 50, height: 50)
                Image(systemName: mode.symbol)
                    .font(LumiTheme.font(size: 15, weight: .semibold))
                    .foregroundStyle(mode.colors[0])
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(mode == .focus ? L10n("专注时间") : mode.kicker)
                    .font(LumiTheme.font(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                Text(LumiLogic.clockString(remaining))
                    .font(LumiTheme.font(size: 23, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText(countsDown: true))
                Text(timer.running ? mode.runningTitle + " · " + L10n("回到计时") : (paused ? L10n("已暂停 · 轻轻继续") : L10n("准备好了吗")))
                    .font(LumiTheme.font(size: 11))
                    .foregroundStyle(LumiTheme.secondaryLabel)
            }
            Spacer(minLength: 4)
            Button {
                if timer.running {
                    store.select(.focus)
                } else {
                    store.select(.focus)
                    store.toggleTimer()
                }
            } label: {
                Image(systemName: timer.running ? "arrow.right" : (paused ? "play.fill" : "play.fill"))
                    .font(LumiTheme.font(size: 16, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(LinearGradient(colors: mode.colors, startPoint: .topLeading, endPoint: .bottomTrailing)))
                    .shadow(color: mode.colors[0].opacity(0.28), radius: 9, y: 4)
            }
            .buttonStyle(LumiPressStyle(scale: 0.9))
            .accessibilityLabel(timer.running ? "回到计时" : (paused ? "继续计时" : "开始计时"))
        }
        .lumiCard(corner: 24, padding: 14)
    }
}

struct DaysCompactCard: View {
    @EnvironmentObject private var store: LumiStore
    @EnvironmentObject private var clock: LumiClock
    let events: [DayEvent]
    let onEdit: (DayEvent) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("日子清单")
                    .font(LumiTheme.font(size: 20, weight: .bold, design: .rounded))
                Spacer()
                Button("倒数日") { store.openDays(.countdowns) }
                    .font(LumiTheme.font(size: 11, weight: .semibold))
                Text("·").foregroundStyle(LumiTheme.tertiaryLabel)
                Button("纪念日") { store.openDays(.anniversaries) }
                    .font(LumiTheme.font(size: 11, weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(LumiTheme.accentForeground)

            if events.isEmpty {
                HStack(spacing: 8) {
                    Text(L10n(store.state.events.isEmpty ? "再记下一个期待，让日子多一点盼头。" : "所有值得期待的日子，都已经在首页主卡里啦。"))
                        .font(LumiTheme.font(size: 12.5))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 10)
            } else {
                VStack(spacing: 2) {
                    ForEach(events) { event in
                        Button { onEdit(event) } label: { row(event) }
                            .buttonStyle(.plain)
                    }
                }
            }
        }
        .lumiCard(corner: 24, padding: 18)
    }

    private func row(_ event: DayEvent) -> some View {
        let moment = LumiLogic.moment(for: event, at: clock.now)
        let right: String = {
            if moment.state == .anniversaryToday { return L10n("今天") }
            if moment.state == .passed { return moment.days > 0 ? L10nFormat("已过 %lld 天", moment.days) : L10n("已抵达") }
            if event.kind == .anniversary && moment.state == .anniversary {
                return L10nFormat("已经走过 %lld 天", max(0, moment.elapsedDays))
            }
            if moment.days > 0 { return L10nFormat("还有 %lld 天", moment.days) }
            return L10n("就在今天")
        }()
        return HStack(spacing: 11) {
            Image(systemName: event.kind.symbol)
                .font(LumiTheme.font(size: 15, weight: .semibold))
                .foregroundStyle(event.primaryColor)
                .frame(width: 36, height: 36)
                .background(Circle().fill(event.primaryColor.opacity(0.14)))
            VStack(alignment: .leading, spacing: 1) {
                Text(event.title)
                    .font(LumiTheme.font(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(rowSubtitle(event, moment))
                    .font(LumiTheme.font(size: 10.5))
                    .foregroundStyle(LumiTheme.secondaryLabel)
            }
            Spacer(minLength: 6)
            Text(right)
                .font(LumiTheme.font(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundStyle(event.primaryColor)
                .monospacedDigit()
            Image(systemName: "chevron.right")
                .font(LumiTheme.font(size: 10, weight: .semibold))
                .foregroundStyle(LumiTheme.tertiaryLabel)
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }

    private func rowSubtitle(_ event: DayEvent, _ moment: Moment) -> String {
        if event.kind == .countdown { return LumiLogic.cnDate(event.date) }
        let start = LumiLogic.cnDate(event.date, includeYear: true, includeWeekday: true)
        return moment.state == .anniversaryNotStarted ? start : L10nFormat("始于 %@", start)
    }
}

struct RomanceCard: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Image(systemName: "sparkles")
                    .font(LumiTheme.font(size: 13, weight: .semibold))
                    .foregroundStyle(LumiTheme.accentForeground)
                Text("浪漫提案")
                    .font(LumiTheme.font(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                Spacer()
            }
            Text(store.localRomance)
                .font(LumiTheme.font(size: 15, weight: .medium))
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .id(store.localRomance)
                .transition(.opacity)
            Button {
                store.nextRomance()
                if store.state.settings.haptics { LumiFeedback.tap() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.clockwise")
                    Text("换一个灵感")
                }
                .font(LumiTheme.font(size: 12, weight: .semibold))
                .foregroundStyle(LumiTheme.secondaryLabel)
            }
            .buttonStyle(LumiPressStyle())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lumiTintedCard([LumiTheme.accentViolet, LumiTheme.accentWarm], corner: 24, padding: 18)
        .animation(reduceMotion ? nil : .smooth(duration: 0.32), value: store.localRomance)
    }
}

struct StickyNoteCard: View {
    @EnvironmentObject private var store: LumiStore
    var onComposingChange: (Bool) -> Void = { _ in }
    @State private var draft = ""
    @State private var composing = false
    @State private var editingID: UUID? = nil
    @State private var showHistory = false
    @FocusState private var focused: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            cardContent(now: context.date.addingTimeInterval(store.state.online.clockOffset))
        }
        .lumiCard(corner: 24, padding: 18)
        .sheet(isPresented: $showHistory) {
            DailyNotesHistorySheet()
                .environmentObject(store)
        }
        .onChange(of: composing) { _, next in
            onComposingChange(next)
        }
    }

    @ViewBuilder
    private func cardContent(now: Date) -> some View {
        let notes = store.dailyNotes(on: now)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label("今日纸条", systemImage: "note.text")
                    .font(LumiTheme.font(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                Spacer()
                if !store.allDailyNotes.isEmpty {
                    Button("往期") { showHistory = true }
                        .font(LumiTheme.font(size: 11.5, weight: .semibold))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
                Button(L10n(composing ? "保存" : "写一张")) {
                    if composing { saveDraft() } else { beginNewNote() }
                }
                .font(LumiTheme.font(size: 11.5, weight: .semibold))
                .foregroundStyle(LumiTheme.accentForeground)
            }
            if composing {
                TextField(editingID == nil ? "再写一条今天的纸条…" : "修改这张纸条…", text: $draft, axis: .vertical)
                    .font(LumiTheme.font(size: 15))
                    .lineLimit(2...6)
                    .focused($focused)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(LumiTheme.raised.opacity(0.7)))
                    .id("today-daily-note-composer")
                    .onChange(of: draft) { _, value in
                        if value.count > 160 { draft = String(value.prefix(160)) }
                    }
            }
            if notes.isEmpty && !composing {
                Text("给今天留一句悄悄话，或者记下一件不想忘记的小事。")
                    .font(LumiTheme.font(size: 12))
                    .foregroundStyle(LumiTheme.secondaryLabel)
            } else {
                ForEach(notes) { note in
                    HStack(alignment: .top, spacing: 8) {
                        Button {
                            beginEditing(note)
                        } label: {
                            Text(note.text)
                                .font(LumiTheme.font(size: 15))
                                .lineSpacing(3)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                                .foregroundStyle(.primary)
                        }
                        .buttonStyle(.plain)
                        Button {
                            if editingID == note.id {
                                composing = false
                                editingID = nil
                                draft = ""
                                focused = false
                            }
                            store.deleteDailyNote(note.id)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(LumiTheme.tertiaryLabel)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("删除纸条")
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(LumiTheme.raised.opacity(0.7)))
                }
            }
        }
    }

    private func beginNewNote() {
        editingID = nil
        draft = ""
        composing = true
        focused = true
    }

    private func beginEditing(_ note: LumiDailyNote) {
        if composing && editingID == note.id { return }
        editingID = note.id
        draft = note.text
        composing = true
        focused = true
    }

    private func saveDraft() {
        let cleaned = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            composing = false
            editingID = nil
            draft = ""
            focused = false
            return
        }
        if let id = editingID {
            _ = store.updateDailyNote(id, text: cleaned)
        } else {
            _ = store.addDailyNote(cleaned)
        }
        composing = false
        editingID = nil
        draft = ""
        focused = false
    }
}

private struct DailyNotesHistorySheet: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.dismiss) private var dismiss

    private var grouped: [(key: String, notes: [LumiDailyNote])] {
        Dictionary(grouping: store.allDailyNotes, by: \.dayKey)
            .map { key, notes in
                (key, notes.sorted { $0.createdAt < $1.createdAt })
            }
            .sorted { $0.key > $1.key }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if grouped.isEmpty {
                        Text("还没有往期纸条。写下的每一条，都会按日期留在这里。")
                            .font(LumiTheme.font(size: 13))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                            .padding(.top, 20)
                    }
                    ForEach(grouped, id: \.key) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(LumiLogic.cnDate(Self.date(from: group.key)))
                                .font(LumiTheme.font(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(LumiTheme.secondaryLabel)
                            ForEach(group.notes) { note in
                                Text(note.text)
                                    .font(LumiTheme.font(size: 15))
                                    .lineSpacing(3)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 11)
                                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(LumiTheme.card))
                                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(LumiTheme.stroke, lineWidth: 0.8))
                            }
                        }
                    }
                }
                .padding(20)
            }
            .background(LumiTheme.background.ignoresSafeArea())
            .navigationTitle("往期纸条")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    LumiToolbarAction(title: "关闭", symbol: "xmark", kind: .neutral) { dismiss() }
                }
            }
        }
    }

    private static func date(from dayKey: String) -> Date {
        let parts = dayKey.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return Date() }
        return LumiLogic.calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)) ?? Date()
    }
}
