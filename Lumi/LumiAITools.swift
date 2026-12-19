import Foundation

/// The local half of 小光's tool calling. Every write goes through the same
/// LumiStore methods as a tap in the UI, so validation, persistence, widgets
/// and notifications stay consistent.
extension LumiStore {
    func aiToolDefinitions() -> [[String: Any]] {
        [
            [
                "type": "function",
                "function": [
                    "name": "create_event",
                    "description": "在拾光里新建一个倒数日或纪念日。用户说『帮我记下 / 创建 / 加一个日子』时使用。日期用 YYYY-MM-DD，时间用 HH:MM；没有说时间就用当前时刻或 00:00。",
                    "parameters": [
                        "type": "object",
                        "properties": [
                            "title": ["type": "string", "description": "简洁的日子名称"],
                            "type": ["type": "string", "enum": ["countdown", "anniversary"]],
                            "date": ["type": "string", "description": "YYYY-MM-DD，本地日期"],
                            "time": ["type": "string", "description": "HH:MM，本地时间"],
                            "note": ["type": "string"],
                            "category": ["type": "string", "enum": ["life", "work", "study", "anniversary", "other"]],
                            "color": ["type": "string", "enum": ["rose", "peach", "sage", "ocean", "violet", "gold"]],
                            "strong_reminder": ["type": "boolean"],
                            "annual": ["type": "boolean", "description": "是否为每年循环的倒数日，例如新年或生日"],
                        ],
                        "required": ["title", "type", "date"],
                    ],
                ],
            ],
            [
                "type": "function",
                "function": [
                    "name": "update_event",
                    "description": "修改已有倒数日或纪念日。优先从上下文里的 ID 使用 event_id；找不到 ID 时才用 or_title 匹配名称。只填需要修改的字段。",
                    "parameters": [
                        "type": "object",
                        "properties": [
                            "event_id": ["type": "string"],
                            "or_title": ["type": "string"],
                            "title": ["type": "string"],
                            "type": ["type": "string", "enum": ["countdown", "anniversary"]],
                            "date": ["type": "string", "description": "YYYY-MM-DD"],
                            "time": ["type": "string", "description": "HH:MM"],
                            "note": ["type": "string"],
                            "category": ["type": "string", "enum": ["life", "work", "study", "anniversary", "other"]],
                            "color": ["type": "string", "enum": ["rose", "peach", "sage", "ocean", "violet", "gold"]],
                            "strong_reminder": ["type": "boolean"],
                            "annual": ["type": "boolean"],
                        ],
                    ],
                ],
            ],
            [
                "type": "function",
                "function": [
                    "name": "set_featured_event",
                    "description": "把某个已存在的日子设为首页主卡；event_id 为空表示恢复自动挑选。",
                    "parameters": [
                        "type": "object",
                        "properties": ["event_id": ["type": "string"]],
                    ],
                ],
            ],
            [
                "type": "function",
                "function": [
                    "name": "set_sticky_note",
                    "description": "修改首页今日纸条，最多 160 个字符；传空字符串清空。",
                    "parameters": [
                        "type": "object",
                        "properties": ["text": ["type": "string"]],
                        "required": ["text"],
                    ],
                ],
            ],
            [
                "type": "function",
                "function": [
                    "name": "calculate_days",
                    "description": "准确计算两个公历日期相隔的日历天数，计算日期差时优先使用本工具，不要心算。",
                    "parameters": [
                        "type": "object",
                        "properties": [
                            "from_date": ["type": "string", "description": "YYYY-MM-DD"],
                            "to_date": ["type": "string", "description": "YYYY-MM-DD"],
                        ],
                        "required": ["from_date", "to_date"],
                    ],
                ],
            ],
            [
                "type": "function",
                "function": [
                    "name": "list_events",
                    "description": "读取当前全部日子的结构化列表（ID、名称、类型、日期、备注）。",
                    "parameters": ["type": "object", "properties": [:]],
                ],
            ],
        ]
    }

    func performAIToolCall(name: String, argumentsJSON: String) -> String {
        let data = Data(argumentsJSON.utf8)
        let args = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        switch name {
        case "create_event": return aiCreateEvent(args)
        case "update_event": return aiUpdateEvent(args)
        case "set_featured_event": return aiSetFeatured(args)
        case "set_sticky_note": return aiSetSticky(args)
        case "calculate_days": return aiCalculateDays(args)
        case "list_events": return aiListEvents()
        default: return aiJSONResult(ok: false, message: "未知工具：\(name)")
        }
    }

    private func aiJSONResult(ok: Bool, message: String, payload: [String: Any] = [:]) -> String {
        var value: [String: Any] = ["ok": ok, "message": message]
        for (key, item) in payload { value[key] = item }
        if let data = try? JSONSerialization.data(withJSONObject: value),
           let text = String(data: data, encoding: .utf8) {
            return text
        }
        return ok ? "{\"ok\":true}" : "{\"ok\":false}"
    }

    private func aiCreateEvent(_ args: [String: Any]) -> String {
        let title = (args["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return aiJSONResult(ok: false, message: "缺少日子名称 title。") }
        let type = EventKind(rawValue: args["type"] as? String ?? "countdown") ?? .countdown
        let dateString = args["date"] as? String ?? ""
        let timeString = args["time"] as? String ?? "00:00"
        guard let date = aiParseDate(dateString, time: timeString) else {
            return aiJSONResult(ok: false, message: "日期格式不对，请使用 YYYY-MM-DD 和 HH:MM。")
        }
        let color = LumiColor(rawValue: args["color"] as? String ?? "") ?? .rose
        let category = LumiEventCategory(rawValue: args["category"] as? String ?? "")
            ?? (type == .anniversary ? .anniversary : .life)
        var event = DayEvent(title: title, kind: type, date: date, color: color)
        event.note = String((args["note"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(180))
        event.category = category
        event.strongReminder = args["strong_reminder"] as? Bool
        event.annual = args["annual"] as? Bool
        saveEvent(event, isNew: true)
        guard let created = state.events.last else {
            return aiJSONResult(ok: false, message: "没有保存成功，请再试一次。")
        }
        return aiJSONResult(
            ok: true,
            message: "已创建「\(created.title)」，日期 \(LumiLogic.cnDate(created.date))，ID \(created.id.uuidString)。",
            payload: ["event_id": created.id.uuidString]
        )
    }

    private func aiUpdateEvent(_ args: [String: Any]) -> String {
        var index: Int?
        if let rawID = args["event_id"] as? String, let id = UUID(uuidString: rawID) {
            index = state.events.firstIndex(where: { $0.id == id })
        }
        if index == nil, let title = args["or_title"] as? String {
            index = state.events.firstIndex(where: { $0.title.localizedCaseInsensitiveCompare(title) == .orderedSame })
        }
        guard let index else {
            return aiJSONResult(ok: false, message: "没有找到要修改的日子。请从上下文里取准确的 event_id。")
        }
        var event = state.events[index]
        if let title = args["title"] as? String {
            let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return aiJSONResult(ok: false, message: "名称不能为空。") }
            event.title = trimmed
        }
        if let typeRaw = args["type"] as? String, let type = EventKind(rawValue: typeRaw) {
            event.kind = type
        }
        if args["date"] != nil || args["time"] != nil {
            let datePart = args["date"] as? String ?? LumiLogic.dateKey(event.date)
            let timePart = args["time"] as? String ?? LumiLogic.hmString(event.date)
            guard let date = aiParseDate(datePart, time: timePart) else {
                return aiJSONResult(ok: false, message: "日期格式不对，请使用 YYYY-MM-DD 和 HH:MM。")
            }
            event.date = date
        }
        if let note = args["note"] as? String {
            event.note = String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(180))
        }
        if let raw = args["category"] as? String, let category = LumiEventCategory(rawValue: raw) {
            event.category = category
        }
        if let raw = args["color"] as? String, let color = LumiColor(rawValue: raw) {
            event.color = color
        }
        if let value = args["strong_reminder"] as? Bool { event.strongReminder = value }
        if let value = args["annual"] as? Bool { event.annual = value }
        saveEvent(event, isNew: false)
        return aiJSONResult(
            ok: true,
            message: "已更新「\(event.title)」：\(LumiLogic.cnDateTime(event.date))。",
            payload: ["event_id": event.id.uuidString]
        )
    }

    private func aiSetFeatured(_ args: [String: Any]) -> String {
        guard let raw = args["event_id"] as? String, !raw.isEmpty else {
            chooseFeatured(nil)
            return aiJSONResult(ok: true, message: "首页主卡已恢复自动挑选。")
        }
        guard let id = UUID(uuidString: raw), let event = state.events.first(where: { $0.id == id }) else {
            return aiJSONResult(ok: false, message: "没有找到这个 event_id。")
        }
        chooseFeatured(event)
        return aiJSONResult(ok: true, message: "已把「\(event.title)」设为首页主卡。")
    }

    private func aiSetSticky(_ args: [String: Any]) -> String {
        let text = String((args["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(160))
        state.stickyNote = text
        showToast(text.isEmpty ? "已清空今日纸条。" : "今日纸条已更新。", symbol: "note.text")
        return aiJSONResult(ok: true, message: text.isEmpty ? "已清空今日纸条。" : "今日纸条已更新。")
    }

    private func aiCalculateDays(_ args: [String: Any]) -> String {
        guard let from = aiParseDayOnly(args["from_date"] as? String ?? ""),
              let to = aiParseDayOnly(args["to_date"] as? String ?? "") else {
            return aiJSONResult(ok: false, message: "日期格式不对，请使用 YYYY-MM-DD。")
        }
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: from, to: to).day ?? 0
        let inclusive = abs(days) + 1
        let direction = days > 0 ? "晚" : (days < 0 ? "早" : "同一天")
        return aiJSONResult(
            ok: true,
            message: "从 \(LumiLogic.dateKey(from)) 到 \(LumiLogic.dateKey(to))：相隔 \(abs(days)) 天（后者比前者\(direction)）；如果首尾都算，共 \(inclusive) 天。",
            payload: ["days": days, "inclusive_days": inclusive]
        )
    }

    private func aiListEvents() -> String {
        let rows: [[String: Any]] = state.events.map { event in
            [
                "event_id": event.id.uuidString,
                "title": event.title,
                "type": event.kind.rawValue,
                "date": LumiLogic.dateKey(event.date),
                "time": LumiLogic.hmString(event.date),
                "note": event.note,
                "category": event.resolvedCategory.rawValue,
                "color": event.color.rawValue,
                "annual": event.isAnnualCountdown,
                "strong_reminder": event.strongReminder == true,
            ]
        }
        let string = (try? JSONSerialization.data(withJSONObject: rows))
            .flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        return aiJSONResult(ok: true, message: "当前共有 \(rows.count) 个日子。", payload: ["events_json": string])
    }

    private func aiParseDayOnly(_ value: String) -> Date? {
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        guard let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return nil }
        let check = calendar.dateComponents([.year, .month, .day], from: date)
        guard check.year == parts[0], check.month == parts[1], check.day == parts[2] else { return nil }
        return date
    }

    private func aiParseDate(_ dateValue: String, time timeValue: String) -> Date? {
        guard let day = aiParseDayOnly(dateValue) else { return nil }
        let timeParts = timeValue.split(separator: ":").compactMap { Int($0) }
        let hour = timeParts.count >= 1 ? timeParts[0] : 0
        let minute = timeParts.count >= 2 ? timeParts[1] : 0
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        let calendar = Calendar.current
        var components = calendar.dateComponents([.year, .month, .day], from: day)
        components.hour = hour
        components.minute = minute
        components.second = 0
        return calendar.date(from: components)
    }
}
