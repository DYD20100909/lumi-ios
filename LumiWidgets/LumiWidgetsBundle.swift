import ActivityKit
import SwiftUI
import WidgetKit

@main
struct LumiWidgetsBundle: WidgetBundle {
    var body: some Widget {
        LumiFocusLiveActivity()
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
