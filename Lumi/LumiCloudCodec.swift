import CryptoKit
import CoreFoundation
import Foundation

/// The eight text/record categories shared with Windows and Android.
/// The string values are the stable wire names stored by the cloud service.
enum LumiCloudCategory: String, CaseIterable, Identifiable, Hashable {
    case days
    case sleep
    case grades
    case todos
    case notes
    case focus
    case preferences
    case ai_chats

    var id: String { rawValue }

    var title: String {
        switch self {
        case .days: return L10n("日子与日记")
        case .sleep: return L10n("睡眠记录")
        case .grades: return L10n("成绩记录")
        case .todos: return L10n("待办事项")
        case .notes: return L10n("每日小记")
        case .focus: return L10n("专注统计")
        case .preferences: return L10n("偏好设置")
        case .ai_chats: return L10n("AI 聊天")
        }
    }

    var detail: String {
        switch self {
        case .days: return L10n("倒数日、纪念日与日记文字")
        case .sleep: return L10n("入睡、醒来、时长、阶段与备注")
        case .grades: return L10n("科目、分数与备注")
        case .todos: return L10n("待办、截止时间与完成状态")
        case .notes: return L10n("每日纸条与置顶便签")
        case .focus: return L10n("每天的专注时长与次数")
        case .preferences: return L10n("语言、外观、强调色与专注时长")
        case .ai_chats: return L10n("只同步聊天文字，不同步图片与 API Key")
        }
    }

    var symbol: String {
        switch self {
        case .days: return "calendar"
        case .sleep: return "bed.double.fill"
        case .grades: return "chart.bar.fill"
        case .todos: return "checkmark.circle.fill"
        case .notes: return "note.text"
        case .focus: return "timer"
        case .preferences: return "slider.horizontal.3"
        case .ai_chats: return "sparkles"
        }
    }
}

enum LumiCloudCodec {
    // MARK: JSON helpers

    private static func object(_ value: Any?) -> [String: Any] { value as? [String: Any] ?? [:] }
    private static func list(_ value: Any?) -> [Any] { value as? [Any] ?? [] }
    private static func text(_ value: Any?, fallback: String = "") -> String {
        (value as? String) ?? fallback
    }
    private static func int(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return number.intValue
    }
    private static func double(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return number.doubleValue
    }
    private static func flag(_ value: Any?) -> Bool? {
        guard let value else { return nil }
        if let bool = value as? Bool { return bool }
        if let number = value as? NSNumber { return number.boolValue }
        return nil
    }
    private static func millis(_ date: Date) -> Int { Int((date.timeIntervalSince1970 * 1000).rounded()) }
    private static func date(millis value: Any?, fallback: Date? = nil) -> Date? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return fallback }
        let raw = number.doubleValue
        guard raw.isFinite, raw > 0 else { return fallback }
        return Date(timeIntervalSince1970: raw / 1000)
    }
    private static func monthDay(_ date: Date, calendar: Calendar = LumiLogic.calendar) -> (String, String) {
        (LumiLogic.dateKey(date), LumiLogic.hmString(date))
    }
    private static func parseDate(_ value: String) -> Date? {
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var components = DateComponents()
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]
        components.hour = 0
        components.minute = 0
        components.second = 0
        return LumiLogic.calendar.date(from: components)
    }
    private static func parseDateTime(date: String, time: String) -> Date? {
        let day = date.split(separator: "-").compactMap { Int($0) }
        let clock = time.split(separator: ":").compactMap { Int($0) }
        guard day.count == 3, clock.count == 2 else { return nil }
        var components = DateComponents()
        components.year = day[0]
        components.month = day[1]
        components.day = day[2]
        components.hour = clock[0]
        components.minute = clock[1]
        components.second = 0
        guard let date = LumiLogic.calendar.date(from: components) else { return nil }
        let rebuilt = LumiLogic.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        guard rebuilt.year == components.year, rebuilt.month == components.month,
              rebuilt.day == components.day, rebuilt.hour == components.hour,
              rebuilt.minute == components.minute else { return nil }
        return date
    }
    static func wireID(_ id: UUID, _ syncID: String?) -> String { syncID ?? id.uuidString }
    static func sameID(_ id: UUID, _ syncID: String?, wire: String) -> Bool {
        syncID == wire || id.uuidString == wire
    }
    static func resolvedID(_ wire: String) -> (UUID, String?) {
        if let uuid = UUID(uuidString: wire) { return (uuid, nil) }
        return (UUID(), wire)
    }

    // MARK: Change detector

    static func canonicalData(_ value: Any) -> Data? {
        try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes])
    }
    static func hash(_ value: Any) -> String {
        guard let data = canonicalData(value) else { return "" }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    static func byteCount(_ value: Any) -> Int { canonicalData(value)?.count ?? 0 }

    // MARK: Counts shown in the sync center / conflict picker

    static func count(for category: LumiCloudCategory, state: AppState, aiMessages: [AIMessage]) -> Int {
        switch category {
        case .days: return state.events.count
        case .sleep: return state.sleepRecords?.count ?? 0
        case .grades: return state.gradeRecords?.count ?? 0
        case .todos: return state.todos?.count ?? 0
        case .notes: return state.dailyNotes?.count ?? 0
        case .focus: return state.stats.count
        case .preferences: return 8
        case .ai_chats: return aiMessages.count
        }
    }
    static func remoteCount(for category: LumiCloudCategory, data: Any) -> Int {
        let root = object(data)
        switch category {
        case .days: return list(root["events"]).count
        case .sleep, .grades: return list(root["records"]).count
        case .todos: return list(root["todos"]).count
        case .notes: return list(root["notes"]).count
        case .focus: return object(root["byDay"]).count
        case .preferences: return object(root["settings"]).count
        case .ai_chats: return list(root["messages"]).count
        }
    }

    // MARK: Export — never includes photos, keys, passcodes or caches.

    static func export(_ category: LumiCloudCategory, state: AppState, aiMessages: [AIMessage]) -> [String: Any] {
        switch category {
        case .days:
            let events: [[String: Any]] = state.events.map { event in
                let dt = event.dateStamp.map { stamp in
                    (String(format: "%04d-%02d-%02d", stamp.year, stamp.month, stamp.day), String(format: "%02d:%02d", stamp.hour, stamp.minute))
                } ?? monthDay(event.date)
                let entries: [[String: Any]] = (event.entries ?? []).compactMap { entry in
                    guard !entry.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                    return [
                        "id": wireID(entry.id, entry.syncID), "text": entry.text,
                        "date": millis(entry.date), "createdAt": millis(entry.date),
                    ]
                }
                return [
                    "id": wireID(event.id, event.syncID), "title": event.title, "type": event.kind.rawValue,
                    "date": dt.0, "time": dt.1, "color": event.color.rawValue, "note": event.note,
                    "category": (event.category ?? (event.kind == .anniversary ? .anniversary : .life)).rawValue,
                    "sample": event.isSample, "annual": event.annual == true,
                    "strongReminder": event.strongReminder == true, "remind": event.remind ?? true,
                    "createdAt": millis(event.createdAt), "updatedAt": millis(event.createdAt), "entries": entries,
                ]
            }
            return ["events": events]
        case .sleep:
            let records: [[String: Any]] = (state.sleepRecords ?? []).map { record in
                var out: [String: Any] = [
                    "id": wireID(record.id, record.syncID), "bedtime": millis(record.bedtime),
                    "wakeTime": millis(record.wakeTime), "quality": record.quality,
                    "awakePeriods": record.awakePeriods ?? "", "note": record.note,
                ]
                if let value = record.deepMinutes { out["deepMinutes"] = value }
                if let value = record.lightMinutes { out["lightMinutes"] = value }
                if let value = record.remMinutes { out["remMinutes"] = value }
                if let value = record.awakeMinutes { out["awakeMinutes"] = value }
                if let value = record.wakeCount { out["wakeCount"] = value }
                return out
            }
            return ["records": records]
        case .grades:
            let records: [[String: Any]] = (state.gradeRecords ?? []).map { record in
                [
                    "id": wireID(record.id, record.syncID), "date": millis(record.date),
                    "subject": record.subject, "title": record.title, "score": record.score,
                    "fullScore": record.fullScore, "note": record.note,
                ]
            }
            return ["records": records]
        case .todos:
            let todos: [[String: Any]] = (state.todos ?? []).map { todo in
                let dateText = todo.dueDate.map { LumiLogic.dateKey($0) } ?? ""
                let timeText = todo.dueDate.map { LumiLogic.hmString($0) } ?? ""
                var out: [String: Any] = [
                    "id": wireID(todo.id, todo.syncID), "title": todo.title, "note": todo.note,
                    "dueDate": dateText, "dueTime": timeText, "important": todo.priority > 0,
                    "completed": todo.isCompleted, "createdAt": millis(todo.createdAt),
                    "updatedAt": millis(todo.completedAt ?? todo.createdAt),
                ]
                if let completedAt = todo.completedAt { out["completedAt"] = millis(completedAt) }
                return out
            }
            return ["todos": todos]
        case .notes:
            let notes: [[String: Any]] = (state.dailyNotes ?? []).filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.map { note in
                [
                    "id": wireID(note.id, note.syncID), "date": note.dayKey, "text": note.text,
                    "createdAt": millis(note.createdAt), "updatedAt": millis(note.createdAt),
                ]
            }
            return ["notes": notes]
        case .focus:
            var byDay: [String: Any] = [:]
            for (day, stat) in state.stats {
                guard let parsed = parseDate(day) else { continue }
                let canonicalDay = LumiLogic.dateKey(parsed)
                byDay[canonicalDay] = ["focusSeconds": stat.focusSeconds, "sessions": stat.sessions]
            }
            return ["byDay": byDay]
        case .preferences:
            var settings: [String: Any] = [:]
            let value = state.settings
            if let language = value.language { settings["language"] = language.rawValue }
            settings["appearance"] = appearanceWire(value.appearance)
            settings["accent"] = value.accentHex ?? LumiTheme.defaultAccentHex
            settings["focusMinutes"] = value.focusMinutes
            settings["shortMinutes"] = value.shortMinutes
            settings["longMinutes"] = value.longMinutes
            settings["cycles"] = value.cycles
            settings["autoNext"] = value.autoNext
            return ["settings": settings]
        case .ai_chats:
            let messages: [[String: Any]] = aiMessages.suffix(60).map { message in
                var out: [String: Any] = [
                    "id": wireID(message.id, message.syncID), "role": message.role,
                    "text": message.text, "createdAt": millis(message.createdAt),
                ]
                if let engine = message.engine { out["engine"] = engine == .deepSeek ? "deepseek" : "local" }
                if let label = message.attachmentLabel, !label.isEmpty { out["attachmentLabel"] = label }
                if let summary = message.attachmentSummary, !summary.isEmpty { out["attachmentSummary"] = summary }
                if let count = message.attachmentCount, count > 0 { out["attachmentCount"] = count }
                return out
            }
            return ["messages": messages]
        }
    }

    private static func appearanceWire(_ appearance: LumiAppearance) -> String {
        switch appearance {
        case .system: return "auto"
        case .light: return "light"
        case .dark: return "dark"
        }
    }

    // MARK: Apply — decode remote JSON defensively and preserve local photo references.

    @discardableResult
    static func apply(_ category: LumiCloudCategory, data: Any, state: inout AppState, aiMessages: inout [AIMessage]) -> Bool {
        let root = object(data)
        switch category {
        case .days: applyDays(root, to: &state)
        case .sleep: applySleep(root, to: &state)
        case .grades: applyGrades(root, to: &state)
        case .todos: applyTodos(root, to: &state)
        case .notes: applyNotes(root, to: &state)
        case .focus: applyFocus(root, to: &state)
        case .preferences: applyPreferences(root, to: &state)
        case .ai_chats: applyAIChats(root, messages: &aiMessages)
        }
        return true
    }

    private static func applyDays(_ root: [String: Any], to state: inout AppState) {
        let localEvents = state.events
        var localByID: [String: DayEvent] = [:]
        for event in localEvents {
            localByID[wireID(event.id, event.syncID)] = event
            localByID[event.id.uuidString] = event
        }
        var events: [DayEvent] = []
        for raw in list(root["events"]) {
            let row = object(raw)
            let remoteID = text(row["id"])
            guard !remoteID.isEmpty else { continue }
            let existing = localByID[remoteID]
            let (id, syncID): (UUID, String?) = {
                if let existing { return (existing.id, existing.syncID ?? (existing.id.uuidString == remoteID ? nil : remoteID)) }
                return resolvedID(remoteID)
            }()
            let parsedDate = parseDateTime(date: text(row["date"]), time: text(row["time"], fallback: "00:00")) ?? existing?.date ?? Date()
            var event = DayEvent(id: id, title: text(row["title"]), kind: EventKind(rawValue: text(row["type"])) ?? .countdown, date: parsedDate)
            event.dateStamp = LumiDateStamp(date: parsedDate)
            event.color = LumiColor(rawValue: text(row["color"])) ?? existing?.color ?? .rose
            event.note = text(row["note"])
            event.category = LumiEventCategory(rawValue: text(row["category"])) ?? existing?.category
            event.createdAt = date(millis: row["createdAt"]) ?? existing?.createdAt ?? Date()
            event.isSample = flag(row["sample"]) ?? false
            event.annual = flag(row["annual"]) ?? false
            event.strongReminder = flag(row["strongReminder"])
            event.remind = flag(row["remind"])
            event.entries = mergedEntries(list(row["entries"]), existing: existing)
            event.templateID = existing?.templateID
            if event.color == existing?.color { event.customColorHex = existing?.customColorHex }
            event.syncID = syncID
            events.append(event)
        }
        state.events = events
    }

    private static func mergedEntries(_ rawEntries: [Any], existing: DayEvent?) -> [DiaryEntry]? {
        let local = existing?.entries ?? []
        var localByID: [String: DiaryEntry] = [:]
        for entry in local {
            localByID[wireID(entry.id, entry.syncID)] = entry
            localByID[entry.id.uuidString] = entry
        }
        var merged: [DiaryEntry] = []
        var matchedLocalIDs = Set<UUID>()
        for raw in rawEntries {
            let row = object(raw)
            let remoteID = text(row["id"])
            guard !remoteID.isEmpty else { continue }
            let existingEntry = localByID[remoteID]
            let (id, syncID): (UUID, String?) = {
                if let existingEntry { return (existingEntry.id, existingEntry.syncID ?? (existingEntry.id.uuidString == remoteID ? nil : remoteID)) }
                return resolvedID(remoteID)
            }()
            let entryDate = date(millis: row["date"]) ?? Date()
            var entry = DiaryEntry(id: id, text: text(row["text"]), date: entryDate,
                                   photoFileName: existingEntry?.photoFileName,
                                   photoAssetID: existingEntry?.photoAssetID)
            entry.syncID = syncID
            merged.append(entry)
            if let existingEntry { matchedLocalIDs.insert(existingEntry.id) }
        }
        // A photo-only diary entry is a local-only asset reference. It has no
        // canonical text to upload, but a cloud pull must never erase it (or
        // the local photo reference it protects). Photos are never uploaded.
        for entry in local where (entry.photoFileName != nil || entry.photoAssetID != nil) && !matchedLocalIDs.contains(entry.id) {
            if !merged.contains(where: { $0.id == entry.id || ($0.syncID != nil && $0.syncID == entry.syncID) }) {
                merged.append(entry)
            }
        }
        return merged.isEmpty ? nil : merged
    }

    private static func applySleep(_ root: [String: Any], to state: inout AppState) {
        var localByID: [String: LumiSleepRecord] = [:]
        for record in state.sleepRecords ?? [] {
            localByID[wireID(record.id, record.syncID)] = record
            localByID[record.id.uuidString] = record
        }
        var records: [LumiSleepRecord] = []
        for raw in list(root["records"]) {
            let row = object(raw)
            let remoteID = text(row["id"])
            guard !remoteID.isEmpty, let bedtime = date(millis: row["bedtime"]), let wake = date(millis: row["wakeTime"]), wake > bedtime else { continue }
            let existing = localByID[remoteID]
            let (id, syncID): (UUID, String?) = {
                if let existing { return (existing.id, existing.syncID ?? (existing.id.uuidString == remoteID ? nil : remoteID)) }
                return resolvedID(remoteID)
            }()
            var record = LumiSleepRecord(id: id, bedtime: bedtime, wakeTime: wake)
            record.quality = min(5, max(1, int(row["quality"]) ?? 3))
            record.note = text(row["note"])
            record.deepMinutes = int(row["deepMinutes"])
            record.lightMinutes = int(row["lightMinutes"])
            record.remMinutes = int(row["remMinutes"])
            record.awakeMinutes = int(row["awakeMinutes"])
            record.wakeCount = int(row["wakeCount"])
            record.awakePeriods = text(row["awakePeriods"]).isEmpty ? nil : text(row["awakePeriods"])
            record.syncID = syncID
            records.append(record)
        }
        state.sleepRecords = records
    }

    private static func applyGrades(_ root: [String: Any], to state: inout AppState) {
        var localByID: [String: LumiGradeRecord] = [:]
        for record in state.gradeRecords ?? [] {
            localByID[wireID(record.id, record.syncID)] = record
            localByID[record.id.uuidString] = record
        }
        var records: [LumiGradeRecord] = []
        for raw in list(root["records"]) {
            let row = object(raw)
            let remoteID = text(row["id"])
            let subject = text(row["subject"]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !remoteID.isEmpty, !subject.isEmpty else { continue }
            let existing = localByID[remoteID]
            let (id, syncID): (UUID, String?) = {
                if let existing { return (existing.id, existing.syncID ?? (existing.id.uuidString == remoteID ? nil : remoteID)) }
                return resolvedID(remoteID)
            }()
            let rawFull = double(row["fullScore"]) ?? 100
            let fullScore = min(100000, max(0.01, rawFull))
            let rawScore = double(row["score"]) ?? 0
            var record = LumiGradeRecord(id: id, date: date(millis: row["date"]) ?? Date(), subject: subject,
                                         title: text(row["title"]), score: min(fullScore, max(0, rawScore)),
                                         fullScore: fullScore, note: text(row["note"]))
            record.syncID = syncID
            records.append(record)
        }
        state.gradeRecords = records
    }

    private static func applyTodos(_ root: [String: Any], to state: inout AppState) {
        var localByID: [String: LumiTodo] = [:]
        for todo in state.todos ?? [] {
            localByID[wireID(todo.id, todo.syncID)] = todo
            localByID[todo.id.uuidString] = todo
        }
        var todos: [LumiTodo] = []
        for raw in list(root["todos"]) {
            let row = object(raw)
            let remoteID = text(row["id"])
            let title = text(row["title"]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !remoteID.isEmpty, !title.isEmpty else { continue }
            let existing = localByID[remoteID]
            let (id, syncID): (UUID, String?) = {
                if let existing { return (existing.id, existing.syncID ?? (existing.id.uuidString == remoteID ? nil : remoteID)) }
                return resolvedID(remoteID)
            }()
            var todo = LumiTodo(id: id, title: title)
            todo.note = text(row["note"])
            let dueDate = text(row["dueDate"])
            let dueTime = text(row["dueTime"], fallback: "09:00")
            if !dueDate.isEmpty { todo.dueDate = parseDateTime(date: dueDate, time: dueTime.isEmpty ? "09:00" : dueTime) }
            todo.isCompleted = flag(row["completed"]) ?? false
            todo.priority = (flag(row["important"]) ?? false) ? 1 : 0
            todo.createdAt = date(millis: row["createdAt"]) ?? Date()
            todo.completedAt = date(millis: row["completedAt"])
            todo.syncID = syncID
            todos.append(todo)
        }
        state.todos = todos
    }

    private static func applyNotes(_ root: [String: Any], to state: inout AppState) {
        var localByID: [String: LumiDailyNote] = [:]
        for note in state.dailyNotes ?? [] {
            localByID[wireID(note.id, note.syncID)] = note
            localByID[note.id.uuidString] = note
        }
        var notes: [LumiDailyNote] = []
        for raw in list(root["notes"]) {
            let row = object(raw)
            let remoteID = text(row["id"])
            let body = text(row["text"]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !remoteID.isEmpty, !body.isEmpty else { continue }
            let existing = localByID[remoteID]
            let (id, syncID): (UUID, String?) = {
                if let existing { return (existing.id, existing.syncID ?? (existing.id.uuidString == remoteID ? nil : remoteID)) }
                return resolvedID(remoteID)
            }()
            var note = LumiDailyNote(id: id, dayKey: text(row["date"]), text: String(body.prefix(160)), createdAt: date(millis: row["createdAt"]) ?? Date())
            note.syncID = syncID
            notes.append(note)
        }
        state.dailyNotes = notes
    }

    private static func applyFocus(_ root: [String: Any], to state: inout AppState) {
        var stats: [String: DayStat] = [:]
        for (day, value) in object(root["byDay"]) {
            guard let parsed = parseDate(day) else { continue }
            let row = object(value)
            let seconds = min(864000, max(0, int(row["focusSeconds"]) ?? 0))
            let sessions = min(100000, max(0, int(row["sessions"]) ?? 0))
            if seconds > 0 || sessions > 0 {
                stats[LumiLogic.dateKey(parsed)] = DayStat(focusSeconds: seconds, sessions: sessions)
            }
        }
        state.stats = stats
    }

    private static func applyPreferences(_ root: [String: Any], to state: inout AppState) {
        let remote = object(root["settings"])
        var settings = state.settings
        if let raw = remote["language"] as? String, let language = LumiLanguage(rawValue: raw) { settings.language = language }
        if let raw = remote["appearance"] as? String {
            switch raw {
            case "auto": settings.appearance = .system
            case "light": settings.appearance = .light
            case "dark": settings.appearance = .dark
            default: break
            }
        }
        if let raw = remote["accent"] as? String, raw.count == 7, raw.hasPrefix("#"),
           raw.dropFirst().allSatisfy({ $0.isHexDigit }) { settings.accentHex = raw.lowercased() }
        if let value = int(remote["focusMinutes"]) { settings.focusMinutes = min(120, max(1, value)) }
        if let value = int(remote["shortMinutes"]) { settings.shortMinutes = min(60, max(1, value)) }
        if let value = int(remote["longMinutes"]) { settings.longMinutes = min(120, max(1, value)) }
        if let value = int(remote["cycles"]) { settings.cycles = min(8, max(2, value)) }
        if let value = flag(remote["autoNext"]) { settings.autoNext = value }
        state.settings = settings
    }

    private static func applyAIChats(_ root: [String: Any], messages: inout [AIMessage]) {
        var localByID: [String: AIMessage] = [:]
        for message in messages {
            localByID[wireID(message.id, message.syncID)] = message
            localByID[message.id.uuidString] = message
        }
        var result: [AIMessage] = []
        for raw in list(root["messages"]).suffix(60) {
            let row = object(raw)
            let remoteID = text(row["id"])
            let role = text(row["role"])
            let body = text(row["text"])
            guard !remoteID.isEmpty, (role == "user" || role == "assistant"), !body.isEmpty else { continue }
            let existing = localByID[remoteID]
            let (id, syncID): (UUID, String?) = {
                if let existing { return (existing.id, existing.syncID ?? (existing.id.uuidString == remoteID ? nil : remoteID)) }
                return resolvedID(remoteID)
            }()
            var message = AIMessage(id: id, role: role, text: body, createdAt: date(millis: row["createdAt"]) ?? Date())
            message.syncID = syncID
            if let label = row["attachmentLabel"] as? String { message.attachmentLabel = label }
            if let summary = row["attachmentSummary"] as? String { message.attachmentSummary = summary }
            if let count = int(row["attachmentCount"]), count > 0 {
                message.attachmentCount = min(6, max(1, count))
            }
            // Thumbnails are a local-only preview. Cloud rows never carry the
            // bytes, so keep the ones already in this device's chat history.
            if let existing { message.attachmentThumbnails = existing.attachmentThumbnails }
            if let raw = row["engine"] as? String {
                message.engine = raw == "deepseek" ? .deepSeek : (raw == "local" ? .local : nil)
            }
            result.append(message)
        }
        messages = result
    }
}
