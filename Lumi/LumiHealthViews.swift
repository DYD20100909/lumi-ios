import Charts
import SwiftUI
import UIKit

private let healthCardCorner: CGFloat = 24

private func healthDurationText(_ minutes: Int) -> String {
    let hours = minutes / 60
    let mins = minutes % 60
    if hours == 0 { return "\(mins) 分钟" }
    if mins == 0 { return "\(hours) 小时" }
    return "\(hours) 小时 \(mins) 分"
}

private func sleepQualityStars(_ quality: Int) -> String {
    let value = max(1, min(5, quality))
    return String(repeating: "★", count: value) + String(repeating: "☆", count: 5 - value)
}

// MARK: - Sleep tracker

struct SleepTrackerView: View {
    @EnvironmentObject private var store: LumiStore
    @State private var editorRecord: LumiSleepRecord?
    @State private var editorIsNew = true
    @State private var style = 0
    @State private var range = 2
    @State private var showAISleepAssistant = false
    @State private var aiSleepDraft = ""

    private var records: [LumiSleepRecord] {
        (store.state.sleepRecords ?? []).sorted { $0.wakeTime < $1.wakeTime }
    }

    private var filtered: [LumiSleepRecord] {
        let cutoff: Date?
        switch range {
        case 0: cutoff = LumiLogic.calendar.date(byAdding: .day, value: -7, to: Date())
        case 1: cutoff = LumiLogic.calendar.date(byAdding: .day, value: -30, to: Date())
        default: cutoff = nil
        }
        guard let cutoff else { return records }
        return records.filter { $0.wakeTime >= cutoff }
    }

    private var averageHours: Double {
        guard !filtered.isEmpty else { return 0 }
        return filtered.map(\.durationHours).reduce(0, +) / Double(filtered.count)
    }

    private var averageQuality: Double {
        guard !filtered.isEmpty else { return 0 }
        return Double(filtered.map(\.quality).reduce(0, +)) / Double(filtered.count)
    }

    private var stagedRecords: [LumiSleepRecord] {
        filtered.filter(\.hasStages)
    }

    private func averageStage(_ keyPath: KeyPath<LumiSleepRecord, Int?>) -> Int {
        let values = stagedRecords.compactMap { $0[keyPath: keyPath] }.filter { $0 > 0 }
        guard !values.isEmpty else { return 0 }
        return Int((Double(values.reduce(0, +)) / Double(values.count)).rounded())
    }

    private var averageSleepScore: Int {
        let values = filtered.compactMap(\.sleepScore)
        guard !values.isEmpty else { return 0 }
        return Int((Double(values.reduce(0, +)) / Double(values.count)).rounded())
    }

    private var aiSleepPrompt: String {
        guard let latest = filtered.last else {
            return "帮我看看睡眠：我想记录深睡、浅睡、快速眼动和清醒的分项数据，请告诉我怎么看这些数据。"
        }
        var parts: [String] = [
            "日期 \(LumiLogic.dateKey(latest.wakeTime))",
            "睡眠 \(healthDurationText(latest.durationMinutes))",
            "质量 \(latest.quality) 星",
        ]
        if latest.hasStages {
            parts.append("深睡 \(healthDurationText(latest.deepMinutes ?? 0))")
            parts.append("浅睡 \(healthDurationText(latest.lightMinutes ?? 0))")
            parts.append("快速眼动 \(healthDurationText(latest.remMinutes ?? 0))")
            parts.append("清醒 \(healthDurationText(latest.awakeMinutes ?? 0))")
        }
        if let score = latest.sleepScore {
            parts.append("拾光参考评分 \(score)")
        }
        return "请分析我的最近一次睡眠，并给出一个睡眠评分和温和建议（仅供参考，不是医疗诊断）：" + parts.joined(separator: "，") + "。"
    }

    private func sleepStageSummary(_ record: LumiSleepRecord) -> String {
        var parts: [String] = []
        if let value = record.deepMinutes, value > 0 { parts.append("深睡 " + healthDurationText(value)) }
        if let value = record.lightMinutes, value > 0 { parts.append("浅睡 " + healthDurationText(value)) }
        if let value = record.remMinutes, value > 0 { parts.append("快速眼动 " + healthDurationText(value)) }
        if let value = record.awakeMinutes, value > 0 { parts.append("清醒 " + healthDurationText(value)) }
        if let count = record.wakeCount, count > 0 { parts.append("夜醒 \(count) 次") }
        if let periods = record.awakePeriods, !periods.isEmpty { parts.append("醒着 \(periods)") }
        if let score = record.sleepScore { parts.append("评分 \(score)") }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                summaryCard
                if !records.isEmpty { stageCard }
                aiSleepCard
                aiSleepScreenshotCard
                chartCard
                recordsCard
            }
            .padding(20)
            .padding(.bottom, LumiLayout.sleepScrollBottomClearance)
        }
        .background(LumiTheme.background.ignoresSafeArea())
        .navigationTitle("睡眠记录")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                LumiToolbarAction(title: "添加", symbol: "plus", kind: .primary) {
                    editorIsNew = true
                    editorRecord = makeNewSleepRecord()
                }
            }
        }
        .sheet(item: $editorRecord) { record in
            SleepRecordEditor(record: record, isNew: editorIsNew)
                .environmentObject(store)
        }
        .sheet(isPresented: $showAISleepAssistant) {
            AIChatSheet(initialDraft: aiSleepDraft)
                .environmentObject(store)
        }
    }

    private var aiSleepCard: some View {
        Button {
            if store.state.settings.haptics { LumiFeedback.tap() }
            aiSleepDraft = aiSleepPrompt
            showAISleepAssistant = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .font(LumiTheme.font(size: 17, weight: .semibold))
                    .foregroundStyle(LumiTheme.accentForeground)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(LumiTheme.accent.opacity(0.14)))
                VStack(alignment: .leading, spacing: 3) {
                    Text("小光解读睡眠")
                        .font(LumiTheme.font(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                    Text("结合深睡、浅睡、快速眼动、清醒和时长，由小光给出睡眠评分和建议。")
                        .font(LumiTheme.font(size: 11))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(LumiTheme.font(size: 11, weight: .semibold))
                    .foregroundStyle(LumiTheme.secondaryLabel)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(LumiPressStyle(scale: 0.985))
        .lumiCard(corner: healthCardCorner, padding: 14)
        .accessibilityHint("打开小光，读取睡眠阶段并给出参考评分和建议")
    }

    private var aiSleepScreenshotCard: some View {
        Button {
            if store.state.settings.haptics { LumiFeedback.tap() }
            aiSleepDraft = "我接下来会发睡眠截图（可能有一张或多张）。请直接读取截图里的睡眠数据：日期、总时长（分钟）、浅睡、深睡、快速眼动、清醒、醒着的时间段和半夜醒了几次。读完后用 create_sleep_record 记下，并把读到的数字列给我核对；看不清或缺失的先问我，不要编造。"
            showAISleepAssistant = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "photo.badge.plus")
                    .font(LumiTheme.font(size: 17, weight: .semibold))
                    .foregroundStyle(LumiTheme.accentForeground)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(LumiTheme.accent.opacity(0.14)))
                VStack(alignment: .leading, spacing: 3) {
                    Text("传睡眠截图，我帮你填")
                        .font(LumiTheme.font(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                    Text("打开小光后点图片按钮，可选多张手表 / 手环的睡眠截图；读数后等你确认再记下。")
                        .font(LumiTheme.font(size: 11))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(LumiTheme.font(size: 11, weight: .semibold))
                    .foregroundStyle(LumiTheme.secondaryLabel)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(LumiPressStyle(scale: 0.985))
        .lumiCard(corner: healthCardCorner, padding: 14)
    }

    private var stageCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("睡眠结构", systemImage: "waveform.path.ecg")
                .font(LumiTheme.font(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(LumiTheme.secondaryLabel)
            if stagedRecords.isEmpty {
                Text("还没有阶段数据。编辑一条睡眠，补上深睡、浅睡、快速眼动、清醒分钟数，拾光会计算参考评分。")
                    .font(LumiTheme.font(size: 12))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 118), spacing: 10, alignment: .leading)],
                    alignment: .leading,
                    spacing: 10
                ) {
                    stageColumn("深睡", minutes: averageStage(\.deepMinutes), color: Color(red: 0.34, green: 0.42, blue: 0.80))
                    stageColumn("浅睡", minutes: averageStage(\.lightMinutes), color: Color(red: 0.55, green: 0.72, blue: 0.94))
                    stageColumn("快速眼动", minutes: averageStage(\.remMinutes), color: Color(red: 0.66, green: 0.50, blue: 0.87))
                    stageColumn("清醒", minutes: averageStage(\.awakeMinutes), color: Color(red: 0.96, green: 0.67, blue: 0.36))
                }
                if averageSleepScore > 0 {
                    Text("平均参考评分 \(averageSleepScore) · 0–100，非医疗测量")
                        .font(LumiTheme.font(size: 11))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                } else {
                    Text("评分由深睡、快速眼动比例、总时长、质量和清醒时间计算，仅供参考。")
                        .font(LumiTheme.font(size: 11))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
            }
        }
        .lumiCard(corner: healthCardCorner, padding: 16)
    }

    private func stageColumn(_ title: String, minutes: Int, color: Color) -> some View {
        HStack(spacing: 8) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n(title))
                    .font(LumiTheme.font(size: 10.5, weight: .semibold))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .lineLimit(1)
                Text(minutes > 0 ? healthDurationText(minutes) : "—")
                    .font(LumiTheme.font(size: 15, weight: .semibold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.68)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(LumiTheme.raised.opacity(0.56)))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(L10n(title)) \(minutes > 0 ? healthDurationText(minutes) : "—")")
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("时间范围", selection: $range) {
                Text("近 7 天").tag(0)
                Text("近 30 天").tag(1)
                Text("全部").tag(2)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: .infinity)
            .accessibilityLabel("时间范围")
            HStack(spacing: 0) {
                summaryColumn(value: healthDurationText(Int(averageHours * 60)), title: "平均睡眠")
                Divider().frame(height: 32)
                summaryColumn(value: String(format: "%.1f", averageQuality), title: "平均质量")
                Divider().frame(height: 32)
                summaryColumn(value: "\(filtered.count)", title: "记录")
            }
            if let latest = filtered.last {
                Text("最近一次：\(LumiLogic.cnDate(latest.wakeTime, includeYear: false, includeWeekday: true)) · \(healthDurationText(latest.durationMinutes)) · \(sleepQualityStars(latest.quality))")
                    .font(LumiTheme.font(size: 11))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .lumiCard(corner: healthCardCorner, padding: 16)
    }

    private func summaryColumn(value: String, title: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(LumiTheme.font(size: 17, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(L10n(title))
                .font(LumiTheme.font(size: 10, weight: .semibold))
                .foregroundStyle(LumiTheme.secondaryLabel)
        }
        .frame(maxWidth: .infinity)
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("睡眠时长趋势", systemImage: "chart.xyaxis.line")
                .font(LumiTheme.font(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .frame(maxWidth: .infinity, alignment: .leading)
            Picker("呈现方式", selection: $style) {
                Text("折线").tag(0)
                Text("柱状").tag(1)
                Text("表格").tag(2)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: .infinity)
            .accessibilityLabel("呈现方式")
            if filtered.isEmpty {
                emptyHint(records.isEmpty ? "点右上角添加第一晚睡眠，趋势会从这一条开始。" : "这段时间没有睡眠记录，切到「全部」看看更早的记录。", symbol: "moon.stars")
            } else if style == 2 {
                sleepRows(filtered.reversed())
            } else {
                HStack(spacing: 8) {
                    if style == 0 {
                        Text("虚线为所选范围的平均睡眠")
                            .font(LumiTheme.font(size: 10.5, weight: .medium))
                            .foregroundStyle(LumiTheme.secondaryLabel)
                    }
                    Spacer(minLength: 4)
                    Text("单位：小时")
                        .font(LumiTheme.font(size: 10.5, weight: .medium))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
                .accessibilityElement(children: .combine)
                sleepChart
            }
        }
        .lumiCard(corner: healthCardCorner, padding: 16)
    }

    /// Pick at most four or five real sleep dates. Swift Charts' automatic
    /// tick selection can otherwise put two localized Chinese dates on top of
    /// each other. Sampling the actual days keeps every label attached to a
    /// night that exists in the chart.
    private var sleepChartXAxisDates: [Date] {
        let calendar = LumiLogic.calendar
        let days = Array(Set(filtered.map { calendar.startOfDay(for: $0.wakeTime) })).sorted()
        guard !days.isEmpty else { return [] }
        let tickLimit = days.count <= 4 ? days.count : (range == 0 ? 4 : 5)
        guard days.count > tickLimit else { return days }
        return (0..<tickLimit).map { step in
            let position = Double(step) * Double(days.count - 1) / Double(tickLimit - 1)
            return days[Int(position.rounded())]
        }
    }

    private func sleepChartTickLabel(_ date: Date) -> String {
        let parts = LumiLogic.calendar.dateComponents([.month, .day], from: date)
        return "\(parts.month ?? 0)/\(parts.day ?? 0)"
    }

    /// Leave breathing room at both ends of the plot so the first and last
    /// point (and their axis labels) are never clipped to "1…".
    private var sleepChartXDomain: ClosedRange<Date> {
        let dates = filtered.map(\.wakeTime).sorted()
        guard let first = dates.first, let last = dates.last else {
            let now = Date()
            return now...now
        }
        let halfDay = 24.0 * 60.0 * 60.0
        let span = max(last.timeIntervalSince(first), halfDay)
        let padding = max(halfDay / 2.0, span * 0.04)
        return first.addingTimeInterval(-padding)...last.addingTimeInterval(padding)
    }

    private var sleepChart: some View {
        Chart(filtered) { record in
            if style == 0 {
                LineMark(
                    x: .value("日期", record.wakeTime, unit: .day),
                    y: .value("小时", record.durationHours)
                )
                .interpolationMethod(.catmullRom)
                .foregroundStyle(LumiTheme.accent)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                PointMark(
                    x: .value("日期", record.wakeTime, unit: .day),
                    y: .value("小时", record.durationHours)
                )
                .foregroundStyle(LumiTheme.accent)
                .symbolSize(42)
                RuleMark(
                    y: .value("平均", averageHours)
                )
                .foregroundStyle(LumiTheme.accent.opacity(0.35))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            } else {
                BarMark(
                    x: .value("日期", record.wakeTime, unit: .day),
                    y: .value("小时", record.durationHours)
                )
                .foregroundStyle(LumiTheme.accent.gradient)
                .cornerRadius(5)
            }
        }
        .chartXScale(domain: sleepChartXDomain)
        .chartXAxis {
            AxisMarks(values: sleepChartXAxisDates) { value in
                AxisGridLine().foregroundStyle(LumiTheme.stroke)
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(verbatim: sleepChartTickLabel(date))
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine().foregroundStyle(LumiTheme.stroke)
                AxisValueLabel {
                    if let hours = value.as(Double.self) {
                        Text(verbatim: String(format: "%.0f", hours))
                    }
                }
            }
        }
        .frame(height: 220)
        .accessibilityLabel("睡眠时长趋势图")
        .accessibilityValue(L10nFormat("共 %lld 条记录，平均睡眠 %@", filtered.count, healthDurationText(Int(averageHours * 60))))
    }

    private var recordsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("全部睡眠记录")
                .font(LumiTheme.font(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(LumiTheme.secondaryLabel)
            if records.isEmpty {
                emptyHint("还没有记录。每一晚都可以记下入睡时间、起床时间和质量。", symbol: "bed.double")
            } else {
                sleepRows(records.reversed())
            }
        }
        .lumiCard(corner: healthCardCorner, padding: 16)
    }

    private func sleepRows(_ items: ReversedCollection<[LumiSleepRecord]>) -> some View {
        VStack(spacing: 8) {
            ForEach(Array(items), id: \.id) { record in
                Button {
                    editorIsNew = false
                    editorRecord = record
                } label: {
                    HStack(alignment: .top, spacing: 9) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(LumiLogic.cnDate(record.wakeTime, includeYear: true, includeWeekday: true))
                                .font(LumiTheme.font(size: 12, weight: .semibold))
                                .foregroundStyle(.primary)
                            Text(healthDurationText(record.durationMinutes))
                                .font(LumiTheme.font(size: 16, weight: .bold, design: .rounded))
                                .foregroundStyle(LumiTheme.accentForeground)
                            if !record.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text(record.note)
                                    .font(LumiTheme.font(size: 11))
                                    .foregroundStyle(LumiTheme.secondaryLabel)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            if record.hasStages {
                                Text(sleepStageSummary(record))
                                    .font(LumiTheme.font(size: 10.5, weight: .medium))
                                    .foregroundStyle(LumiTheme.secondaryLabel)
                                    .multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer(minLength: 4)
                        Text(sleepQualityStars(record.quality))
                            .font(LumiTheme.font(size: 11))
                            .foregroundStyle(Color(red: 0.96, green: 0.63, blue: 0.22))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(LumiTheme.raised.opacity(0.68)))
                }
                .buttonStyle(LumiPressStyle(scale: 0.985))
            }
        }
    }

    private func emptyHint(_ text: String, symbol: String) -> some View {
        VStack(spacing: 7) {
            Image(systemName: symbol)
                .font(LumiTheme.font(size: 20, weight: .semibold))
                .foregroundStyle(LumiTheme.secondaryLabel)
            Text(L10n(text))
                .font(LumiTheme.font(size: 12))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
    }

    private func makeNewSleepRecord() -> LumiSleepRecord {
        let cal = LumiLogic.calendar
        let now = Date()
        let wake = cal.date(bySettingHour: 7, minute: 0, second: 0, of: now) ?? now
        let bed = cal.date(byAdding: .day, value: -1, to: wake) ?? wake.addingTimeInterval(-8 * 3600)
        return LumiSleepRecord(bedtime: bed, wakeTime: wake, quality: 3)
    }
}

private struct SleepRecordEditor: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.dismiss) private var dismiss
    let record: LumiSleepRecord
    let isNew: Bool
    @State private var bedtime: Date
    @State private var wakeTime: Date
    @State private var quality: Int
    @State private var note: String
    @State private var errorText: String?
    @State private var deepMinutes: Int
    @State private var lightMinutes: Int
    @State private var remMinutes: Int
    @State private var awakeMinutes: Int
    @State private var wakeCount: Int
    @State private var awakePeriods: String

    init(record: LumiSleepRecord, isNew: Bool) {
        self.record = record
        self.isNew = isNew
        _bedtime = State(initialValue: record.bedtime)
        _wakeTime = State(initialValue: record.wakeTime)
        _quality = State(initialValue: record.quality)
        _note = State(initialValue: record.note)
        _deepMinutes = State(initialValue: record.deepMinutes ?? 0)
        _lightMinutes = State(initialValue: record.lightMinutes ?? 0)
        _remMinutes = State(initialValue: record.remMinutes ?? 0)
        _awakeMinutes = State(initialValue: record.awakeMinutes ?? 0)
        _wakeCount = State(initialValue: record.wakeCount ?? 0)
        _awakePeriods = State(initialValue: record.awakePeriods ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("睡眠时间") {
                    DatePicker("入睡时间", selection: $bedtime, displayedComponents: [.date, .hourAndMinute])
                    DatePicker("起床时间", selection: $wakeTime, displayedComponents: [.date, .hourAndMinute])
                    Text("总时长：\(healthDurationText(max(0, Int(wakeTime.timeIntervalSince(bedtime) / 60))))")
                        .font(LumiTheme.font(size: 12, weight: .medium))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                    if let errorText {
                        Text(errorText)
                            .font(LumiTheme.font(size: 12))
                            .foregroundStyle(.red)
                    }
                }
                Section("睡眠质量") {
                    Picker("睡眠质量", selection: $quality) {
                        ForEach(1...5, id: \.self) { value in
                            Text("\(value) 星").tag(value)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text(sleepQualityStars(quality))
                        .font(LumiTheme.font(size: 18))
                        .foregroundStyle(Color(red: 0.96, green: 0.63, blue: 0.22))
                        .frame(maxWidth: .infinity, alignment: .center)
                }
                Section("睡眠阶段（手表 / 手环，选填）") {
                    TextField("深睡（分钟）", value: $deepMinutes, format: .number)
                        .keyboardType(.numberPad)
                    TextField("浅睡（分钟）", value: $lightMinutes, format: .number)
                        .keyboardType(.numberPad)
                    TextField("快速眼动（分钟）", value: $remMinutes, format: .number)
                        .keyboardType(.numberPad)
                    TextField("清醒（分钟）", value: $awakeMinutes, format: .number)
                        .keyboardType(.numberPad)
                    Text("直接照抄手表或手环的深睡、浅睡、快速眼动和清醒分钟数；没有就留 0。全部选填。填写阶段后，拾光会自动计算参考评分。")
                        .font(LumiTheme.font(size: 11))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
                Section("夜醒情况（选填）") {
                    TextField("半夜醒了几次", value: $wakeCount, format: .number)
                        .keyboardType(.numberPad)
                    TextField("醒着的时间段（选填）", text: $awakePeriods)
                    Text("例如 03:10-03:40、05:20。没有可留空。")
                        .font(LumiTheme.font(size: 11))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                }
                Section("备注") {
                    TextField("可选的备注", text: $note, axis: .vertical)
                        .lineLimit(2...5)
                }
                if !isNew {
                    Section {
                        Button(role: .destructive) {
                            store.deleteSleepRecord(record.id)
                            dismiss()
                        } label: {
                            Text("删除这条记录")
                        }
                    }
                }
            }
            .navigationTitle(isNew ? "添加睡眠记录" : "编辑睡眠记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    LumiToolbarAction(title: "取消", symbol: "xmark", kind: .neutral) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    LumiToolbarAction(title: "保存", symbol: "checkmark", kind: .primary) { save() }
                }
            }
        }
    }

    private func save() {
        let minutes = Int(wakeTime.timeIntervalSince(bedtime) / 60)
        guard minutes > 0 else {
            errorText = "起床时间需要晚于入睡时间。"
            return
        }
        guard minutes <= 24 * 60 else {
            errorText = "单次睡眠不能超过 24 小时。"
            return
        }
        guard deepMinutes >= 0, lightMinutes >= 0, remMinutes >= 0, awakeMinutes >= 0 else {
            errorText = "睡眠阶段分钟数不能小于 0。"
            return
        }
        let stageTotal = deepMinutes + lightMinutes + remMinutes + awakeMinutes
        guard stageTotal <= minutes else {
            errorText = "睡眠阶段时长总和不能超过总睡眠时长，请检查深睡、浅睡、快速眼动和清醒分钟数。"
            return
        }
        guard wakeCount >= 0, wakeCount <= 99 else {
            errorText = "半夜醒了几次需要填 0 到 99 之间的整数。"
            return
        }
        let periodText = awakePeriods.trimmingCharacters(in: .whitespacesAndNewlines)
        guard periodText.count <= 120 else {
            errorText = "醒着的时间段最多写 120 个字。"
            return
        }
        var updated = record
        updated.bedtime = bedtime
        updated.wakeTime = wakeTime
        updated.quality = max(1, min(5, quality))
        updated.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.wakeCount = wakeCount > 0 ? wakeCount : nil
        updated.awakePeriods = periodText.isEmpty ? nil : periodText
        if stageTotal > 0 {
            updated.deepMinutes = deepMinutes
            updated.lightMinutes = lightMinutes
            updated.remMinutes = remMinutes
            updated.awakeMinutes = awakeMinutes
        } else {
            updated.deepMinutes = nil
            updated.lightMinutes = nil
            updated.remMinutes = nil
            updated.awakeMinutes = nil
        }
        if isNew { store.addSleepRecord(updated) } else { store.updateSleepRecord(updated) }
        dismiss()
    }
}

// MARK: - Grade tracker

struct GradeTrackerView: View {
    @EnvironmentObject private var store: LumiStore
    @State private var editorRecord: LumiGradeRecord?
    @State private var editorIsNew = true
    @State private var style = 0
    @State private var subjectFilter = ""
    @State private var showAIGradeAssistant = false

    private var records: [LumiGradeRecord] {
        (store.state.gradeRecords ?? []).sorted { $0.date < $1.date }
    }

    private var subjects: [String] {
        Array(Set(records.map { $0.subject.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })).sorted()
    }

    private var filtered: [LumiGradeRecord] {
        guard !subjectFilter.isEmpty else { return records }
        return records.filter { $0.subject == subjectFilter }
    }

    private var trendPoints: [GradeTrendPoint] {
        let cal = LumiLogic.calendar
        let grouped = Dictionary(grouping: filtered) { cal.startOfDay(for: $0.date) }
        return grouped.map { day, rows in
            GradeTrendPoint(
                date: day,
                percentage: rows.map(\.percentage).reduce(0, +) / Double(max(1, rows.count))
            )
        }
        .sorted { $0.date < $1.date }
    }

    private var subjectAverages: [GradeTrendPoint] {
        subjects.map { subject in
            let rows = records.filter { $0.subject == subject }
            let avg = rows.map(\.percentage).reduce(0, +) / Double(max(1, rows.count))
            return GradeTrendPoint(date: rows.first?.date ?? Date(), percentage: avg, subject: subject)
        }
        .sorted { $0.percentage > $1.percentage }
    }

    private var averagePercentage: Double {
        guard !filtered.isEmpty else { return 0 }
        return filtered.map(\.percentage).reduce(0, +) / Double(filtered.count)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                summaryCard
                aiGradeCard
                chartCard
                recordsCard
            }
            .padding(20)
            .padding(.bottom, LumiLayout.tabContentBottomClearance)
        }
        .background(LumiTheme.background.ignoresSafeArea())
        .navigationTitle("成绩记录")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                LumiToolbarAction(title: "添加", symbol: "plus", kind: .primary) {
                    editorIsNew = true
                    editorRecord = LumiGradeRecord()
                }
            }
        }
        .sheet(item: $editorRecord) { record in
            GradeRecordEditor(record: record, isNew: editorIsNew)
                .environmentObject(store)
        }
        .sheet(isPresented: $showAIGradeAssistant) {
            AIChatSheet(initialDraft: L10n("帮我记一条成绩："))
                .environmentObject(store)
        }
    }

    private var aiGradeCard: some View {
        Button {
            if store.state.settings.haptics { LumiFeedback.tap() }
            showAIGradeAssistant = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .font(LumiTheme.font(size: 17, weight: .semibold))
                    .foregroundStyle(LumiTheme.accentForeground)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(LumiTheme.accent.opacity(0.14)))
                VStack(alignment: .leading, spacing: 3) {
                    Text("小光代记")
                        .font(LumiTheme.font(size: 13, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                    Text("说一句「数学期中 95 分，满分 100 分」，确认后记入。")
                        .font(LumiTheme.font(size: 11))
                        .foregroundStyle(LumiTheme.secondaryLabel)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right")
                    .font(LumiTheme.font(size: 11, weight: .semibold))
                    .foregroundStyle(LumiTheme.secondaryLabel)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(LumiPressStyle(scale: 0.985))
        .lumiCard(corner: healthCardCorner, padding: 14)
        .accessibilityHint("打开小光，填写或修改成绩，确认后写入")
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 0) {
                summaryColumn(value: filtered.isEmpty ? "—" : "\(Int(averagePercentage.rounded()))%", title: "平均得分率")
                Divider().frame(height: 32)
                summaryColumn(value: "\(filtered.count)", title: "记录")
                Divider().frame(height: 32)
                summaryColumn(value: filtered.last.map { "\(Int($0.percentage.rounded()))%" } ?? "—", title: "最近一次")
            }
            if !subjects.isEmpty {
                Picker("科目", selection: $subjectFilter) {
                    Text("全部科目").tag("")
                    ForEach(subjects, id: \.self) { subject in
                        Text(subject).tag(subject)
                    }
                }
                .pickerStyle(.menu)
            }
        }
        .lumiCard(corner: healthCardCorner, padding: 16)
    }

    private func summaryColumn(value: String, title: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(LumiTheme.font(size: 18, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(L10n(title))
                .font(LumiTheme.font(size: 10, weight: .semibold))
                .foregroundStyle(LumiTheme.secondaryLabel)
        }
        .frame(maxWidth: .infinity)
    }

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Label("成绩趋势", systemImage: "chart.bar.xaxis")
                    .font(LumiTheme.font(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(LumiTheme.secondaryLabel)
                Spacer()
                Picker("呈现方式", selection: $style) {
                    Text("折线").tag(0)
                    Text("柱状").tag(1)
                    Text("表格").tag(2)
                }
                .pickerStyle(.segmented)
                .frame(width: 210)
            }
            if filtered.isEmpty {
                emptyHint("点右上角添加一次考试或作业成绩，这里会画出趋势。", symbol: "chart.line.uptrend.xyaxis")
            } else if style == 2 {
                gradeRows(filtered.reversed())
            } else if style == 1 {
                subjectBarChart
            } else {
                gradeLineChart
            }
        }
        .lumiCard(corner: healthCardCorner, padding: 16)
    }

    private var gradeLineChart: some View {
        Chart(trendPoints) { point in
            LineMark(
                x: .value("日期", point.date, unit: .day),
                y: .value("得分率", point.percentage)
            )
            .interpolationMethod(.catmullRom)
            .foregroundStyle(LumiTheme.accent)
            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
            PointMark(
                x: .value("日期", point.date, unit: .day),
                y: .value("得分率", point.percentage)
            )
            .foregroundStyle(LumiTheme.accent)
            .symbolSize(48)
            RuleMark(y: .value("平均", averagePercentage))
                .foregroundStyle(LumiTheme.accent.opacity(0.35))
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
        }
        .chartYScale(domain: 0...100)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { value in
                AxisGridLine().foregroundStyle(LumiTheme.stroke)
                AxisValueLabel(format: .dateTime.month().day())
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine().foregroundStyle(LumiTheme.stroke)
                AxisValueLabel()
            }
        }
        .frame(height: 220)
        .accessibilityLabel("成绩得分率趋势图")
    }

    private var subjectBarChart: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("各科平均得分率")
                .font(LumiTheme.font(size: 11, weight: .semibold))
                .foregroundStyle(LumiTheme.secondaryLabel)
            Chart(subjectAverages) { point in
                BarMark(
                    x: .value("得分率", point.percentage),
                    y: .value("科目", point.subject ?? "")
                )
                .foregroundStyle(LumiTheme.accent.gradient)
                .cornerRadius(5)
            }
            .chartXScale(domain: 0...100)
            .frame(height: max(100, CGFloat(subjectAverages.count) * 44 + 30))
            .accessibilityLabel("各科平均得分率柱状图")
        }
    }

    private var recordsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("全部成绩记录")
                .font(LumiTheme.font(size: 13, weight: .bold, design: .rounded))
                .foregroundStyle(LumiTheme.secondaryLabel)
            if records.isEmpty {
                emptyHint("记录成绩时可以写科目、考试名称、分数和满分。", symbol: "graduationcap")
            } else {
                gradeRows(records.reversed())
            }
        }
        .lumiCard(corner: healthCardCorner, padding: 16)
    }

    private func gradeRows(_ items: ReversedCollection<[LumiGradeRecord]>) -> some View {
        VStack(spacing: 8) {
            ForEach(Array(items), id: \.id) { record in
                Button {
                    editorIsNew = false
                    editorRecord = record
                } label: {
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(record.subject)
                                .font(LumiTheme.font(size: 13, weight: .bold))
                            Text(record.title.isEmpty ? "未命名考试" : record.title)
                                .font(LumiTheme.font(size: 11.5, weight: .medium))
                                .foregroundStyle(LumiTheme.secondaryLabel)
                            Text(LumiLogic.cnDate(record.date, includeYear: true, includeWeekday: false))
                                .font(LumiTheme.font(size: 10.5))
                                .foregroundStyle(LumiTheme.tertiaryLabel)
                        }
                        Spacer(minLength: 4)
                        VStack(alignment: .trailing, spacing: 1) {
                            Text("\(record.percentage, specifier: "%.1f")%")
                                .font(LumiTheme.font(size: 18, weight: .bold, design: .rounded))
                                .foregroundStyle(LumiTheme.accentForeground)
                            Text("\(record.score, specifier: "%.1f") / \(record.fullScore, specifier: "%.1f")")
                                .font(LumiTheme.font(size: 10.5, weight: .medium))
                                .foregroundStyle(LumiTheme.secondaryLabel)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(LumiTheme.raised.opacity(0.68)))
                }
                .buttonStyle(LumiPressStyle(scale: 0.985))
            }
        }
    }

    private func emptyHint(_ text: String, symbol: String) -> some View {
        VStack(spacing: 7) {
            Image(systemName: symbol)
                .font(LumiTheme.font(size: 20, weight: .semibold))
                .foregroundStyle(LumiTheme.secondaryLabel)
            Text(L10n(text))
                .font(LumiTheme.font(size: 12))
                .foregroundStyle(LumiTheme.secondaryLabel)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
    }
}

private struct GradeTrendPoint: Identifiable {
    let id = UUID()
    let date: Date
    let percentage: Double
    var subject: String? = nil
}

private struct GradeRecordEditor: View {
    @EnvironmentObject private var store: LumiStore
    @Environment(\.dismiss) private var dismiss
    let record: LumiGradeRecord
    let isNew: Bool
    @State private var date: Date
    @State private var subject: String
    @State private var title: String
    @State private var score: Double
    @State private var fullScore: Double
    @State private var note: String
    @State private var errorText: String?

    init(record: LumiGradeRecord, isNew: Bool) {
        self.record = record
        self.isNew = isNew
        _date = State(initialValue: record.date)
        _subject = State(initialValue: record.subject)
        _title = State(initialValue: record.title)
        _score = State(initialValue: record.score)
        _fullScore = State(initialValue: record.fullScore)
        _note = State(initialValue: record.note)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("成绩信息") {
                    DatePicker("日期", selection: $date, displayedComponents: [.date])
                    TextField("科目（必填）", text: $subject)
                    TextField("考试 / 作业名称", text: $title)
                    HStack {
                        Text("得分")
                        Spacer()
                        TextField("0", value: $score, format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 88)
                    }
                    HStack {
                        Text("满分")
                        Spacer()
                        TextField("100", value: $fullScore, format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 88)
                    }
                    if let errorText {
                        Text(errorText)
                            .font(LumiTheme.font(size: 12))
                            .foregroundStyle(.red)
                    }
                }
                Section("备注") {
                    TextField("可选的备注", text: $note, axis: .vertical)
                        .lineLimit(2...5)
                }
                if !isNew {
                    Section {
                        Button(role: .destructive) {
                            store.deleteGradeRecord(record.id)
                            dismiss()
                        } label: {
                            Text("删除这条记录")
                        }
                    }
                }
            }
            .navigationTitle(isNew ? "添加成绩" : "编辑成绩")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    LumiToolbarAction(title: "取消", symbol: "xmark", kind: .neutral) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    LumiToolbarAction(title: "保存", symbol: "checkmark", kind: .primary) { save() }
                }
            }
        }
    }

    private func save() {
        let cleanedSubject = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedSubject.isEmpty else {
            errorText = "请填写科目名称。"
            return
        }
        guard fullScore > 0 else {
            errorText = "满分需要大于 0。"
            return
        }
        guard score >= 0, score <= fullScore else {
            errorText = "得分需要在 0 到满分之间。"
            return
        }
        var updated = record
        updated.date = date
        updated.subject = cleanedSubject
        updated.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        updated.score = score
        updated.fullScore = fullScore
        updated.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if isNew { store.addGradeRecord(updated) } else { store.updateGradeRecord(updated) }
        dismiss()
    }
}
