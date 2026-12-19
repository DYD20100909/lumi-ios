import ActivityKit
import SwiftUI
import WidgetKit

@main
struct LumiWidgetsBundle: WidgetBundle {
    var body: some Widget {
        LumiFocusLiveActivity()
        LumiCountdownWidget()
    }
}

struct LumiFocusLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LumiActivityAttributes.self) { context in
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.18), lineWidth: 4)
                    Circle()
                        .trim(from: 0, to: max(0.02, min(1, context.state.progress)))
                        .stroke(Color(red: 0.92, green: 0.45, blue: 0.57), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Image(systemName: context.state.paused ? "pause.fill" : "hourglass")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                }
                .frame(width: 42, height: 42)
                VStack(alignment: .leading, spacing: 3) {
                    Text(context.attributes.appName)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.65))
                    Text(context.state.paused ? "已暂停 · \(context.state.modeTitle)" : context.state.modeTitle)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                    if context.state.paused {
                        Text("回到拾光继续这一轮")
                            .font(.system(size: 11))
                            .foregroundStyle(.white.opacity(0.7))
                    } else {
                        Text(timerInterval: Date()...context.state.endsAt, countsDown: true)
                            .font(.system(size: 25, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                    }
                }
                Spacer(minLength: 0)
                Text(context.state.cycleText)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
                    .multilineTextAlignment(.trailing)
            }
            .padding(16)
            .activityBackgroundTint(Color(red: 0.10, green: 0.085, blue: 0.12))
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: context.state.paused ? "pause.fill" : "hourglass")
                        .foregroundStyle(Color(red: 0.95, green: 0.52, blue: 0.65))
                        .font(.system(size: 16, weight: .semibold))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.cycleText)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.state.paused ? "已暂停" : context.state.modeTitle)
                        .font(.system(size: 13, weight: .bold))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if context.state.paused {
                        Text("回到拾光继续这一轮")
                            .font(.system(size: 12, weight: .medium))
                    } else {
                        Text(timerInterval: Date()...context.state.endsAt, countsDown: true)
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .monospacedDigit()
                    }
                }
            } compactLeading: {
                Image(systemName: context.state.paused ? "pause.fill" : "hourglass")
                    .foregroundStyle(Color(red: 0.95, green: 0.52, blue: 0.65))
            } compactTrailing: {
                if context.state.paused {
                    Text("暂停").font(.system(size: 10, weight: .semibold))
                } else {
                    Text(timerInterval: Date()...context.state.endsAt, countsDown: true)
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .frame(width: 48)
                }
            } minimal: {
                Image(systemName: context.state.paused ? "pause.fill" : "hourglass")
                    .foregroundStyle(Color(red: 0.95, green: 0.52, blue: 0.65))
            }
        }
    }
}

struct LumiCountdownWidgetEntry: TimelineEntry {
    let date: Date
    let snapshot: LumiWidgetSnapshot

    var days: Int {
        let calendar = Calendar.current
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: snapshot.targetDate)).day ?? 0
    }
}

struct LumiCountdownWidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> LumiCountdownWidgetEntry {
        LumiCountdownWidgetEntry(date: Date(), snapshot: .fallback)
    }

    func getSnapshot(in context: Context, completion: @escaping (LumiCountdownWidgetEntry) -> Void) {
        completion(LumiCountdownWidgetEntry(date: Date(), snapshot: LumiWidgetStore.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LumiCountdownWidgetEntry>) -> Void) {
        let now = Date()
        let entry = LumiCountdownWidgetEntry(date: now, snapshot: LumiWidgetStore.load())
        let nextMidnight = Calendar.current.nextDate(after: now, matching: DateComponents(hour: 0, minute: 1), matchingPolicy: .nextTime) ?? now.addingTimeInterval(3600)
        completion(Timeline(entries: [entry], policy: .after(nextMidnight)))
    }
}

struct LumiCountdownWidgetView: View {
    let entry: LumiCountdownWidgetEntry
    @Environment(\.widgetFamily) private var family

    @ViewBuilder private var content: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Text("\(abs(entry.days))").font(.system(size: 25, weight: .bold, design: .rounded))
                    Text(entry.days >= 0 ? "天后" : "天前").font(.system(size: 9, weight: .semibold))
                }
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text("拾光").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                Text(entry.snapshot.title).font(.system(size: 13, weight: .bold)).lineLimit(1)
                Text(entry.days == 0 ? "就是今天" : (entry.days > 0 ? "还有 \(entry.days) 天" : "已经 \(-entry.days) 天"))
                    .font(.system(size: 11, weight: .semibold))
            }
        case .accessoryInline:
            Text("\(entry.snapshot.title) · \(entry.days >= 0 ? "还有\(entry.days)天" : "已过\(-entry.days)天")")
        default:
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    Image(systemName: "sparkles").font(.system(size: 10, weight: .semibold))
                    Text("拾光 Lumi").font(.system(size: 10, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(.secondary)
                Text(entry.snapshot.title)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
                if entry.days == 0 {
                    Text("就是今天").font(.system(size: 24, weight: .bold, design: .rounded)).foregroundStyle(Color(red: 0.87, green: 0.39, blue: 0.52))
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(abs(entry.days))").font(.system(size: family == .systemMedium ? 38 : 34, weight: .bold, design: .rounded))
                        Text(entry.days > 0 ? "天后" : "天前").font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(Color(red: 0.87, green: 0.39, blue: 0.52))
                }
            }
        }
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .containerBackground(for: .widget) {
                if family == .accessoryCircular || family == .accessoryRectangular || family == .accessoryInline {
                    Color.clear
                } else {
                    LinearGradient(colors: [Color(red: 0.99, green: 0.95, blue: 0.96), Color(red: 0.96, green: 0.91, blue: 0.94)], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
    }
}

struct LumiCountdownWidget: Widget {
    let kind: String = "LumiCountdownWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: LumiCountdownWidgetProvider()) { entry in
            LumiCountdownWidgetView(entry: entry)
        }
        .configurationDisplayName("拾光倒计时")
        .description("把最重要的那一天留在桌面上。")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}
