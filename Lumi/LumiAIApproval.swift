import Foundation

/// Human-readable confirmation cards for every mutating 小光 tool. The card is
/// built locally from the same arguments that will be executed, so a model
/// cannot quietly change its user-facing description between approval and run.
extension LumiStore {
    func aiApprovalRequest(name: String, args: [String: Any]) -> AIApprovalRequest {
        switch name {
        case "create_event":
            let kind = EventKind(rawValue: aiApprovalText(args, "type")) ?? .countdown
            let rawTitle = aiApprovalText(args, "title")
            let title = rawTitle.isEmpty ? "未命名日子" : rawTitle
            var lines = ["类型：\(kind.title)"]
            lines.append("日期：\(aiApprovalWhen(args))")
            if !aiApprovalText(args, "category").isEmpty,
               let category = LumiEventCategory(rawValue: aiApprovalText(args, "category")) {
                lines.append("分类：\(category.title)")
            }
            let color = aiApprovalText(args, "color")
            if let color = LumiColor(rawValue: color) {
                lines.append("颜色：\(color.name)（\(color.hex)）")
            }
            let customHex = aiApprovalText(args, "custom_color_hex")
            if !customHex.isEmpty { lines.append("自定义颜色：\(customHex)") }
            if (args["strong_reminder"] as? Bool) == true { lines.append("强提醒：开启") }
            if (args["annual"] as? Bool) == true { lines.append("每年重复：开启") }
            let note = aiApprovalText(args, "note")
            if !note.isEmpty { lines.append("备注：\(aiApprovalShort(note, limit: 150))") }
            return AIApprovalRequest(
                title: "新建\(kind.title)「\(title)」",
                detail: lines.joined(separator: "\n"),
                icon: "plus.circle.fill",
                destructive: false
            )

        case "update_event":
            let match = aiResolveEvent(args)
            let fallback = aiApprovalText(args, "or_title")
            let subject = match?.event.title ?? (fallback.isEmpty ? "未找到的日子" : fallback)
            var lines: [String] = []
            if let raw = args["title"] as? String {
                let new = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if let old = match?.event.title { lines.append("名称：\(old) → \(new)") }
                else { lines.append("名称：\(new)") }
            }
            if let raw = args["type"] as? String {
                let title = EventKind(rawValue: raw)?.title ?? raw
                if let old = match?.event.kind.title { lines.append("类型：\(old) → \(title)") }
                else { lines.append("类型：\(title)") }
            }
            if let raw = args["date"] as? String {
                let old = match.map { LumiLogic.dateKey($0.event.date) } ?? "原值"
                lines.append("日期：\(old) → \(raw)")
            }
            if let raw = args["time"] as? String {
                let old = match.map { LumiLogic.hmString($0.event.date) } ?? "原值"
                lines.append("时间：\(old) → \(raw)")
            }
            if let raw = args["note"] as? String {
                if let old = match?.event.note {
                    lines.append("备注：\(aiApprovalShort(old)) → \(aiApprovalShort(raw))")
                } else {
                    lines.append("备注：\(aiApprovalShort(raw))")
                }
            }
            if let raw = args["category"] as? String {
                let new = LumiEventCategory(rawValue: raw)?.title ?? raw
                if let old = match?.event.resolvedCategory.title { lines.append("分类：\(old) → \(new)") }
                else { lines.append("分类：\(new)") }
            }
            if let raw = args["color"] as? String {
                let new = LumiColor(rawValue: raw)?.name ?? raw
                if let old = match?.event.color.name { lines.append("颜色：\(old) → \(new)") }
                else { lines.append("颜色：\(new)") }
            }
            if let raw = args["custom_color_hex"] as? String {
                let new = raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "清除" : raw
                lines.append("自定义颜色：\(new)")
            }
            if let value = args["strong_reminder"] as? Bool {
                lines.append("强提醒：\(value ? "开启" : "关闭")")
            }
            if let value = args["annual"] as? Bool {
                lines.append("每年重复：\(value ? "开启" : "关闭")")
            }
            if lines.isEmpty { lines.append("没有提供可识别的修改项。") }
            return AIApprovalRequest(
                title: "修改日子「\(subject)」",
                detail: lines.joined(separator: "\n"),
                icon: "pencil.circle.fill",
                destructive: false
            )

        case "delete_event":
            guard let match = aiResolveEvent(args) else {
                return AIApprovalRequest(
                    title: "删除一个日子",
                    detail: "没有找到对应的日子。系统不会更改任何数据，确认后只会返回未找到的错误。",
                    icon: "trash.fill",
                    destructive: true
                )
            }
            let event = match.event
            var lines = [
                "类型：\(event.kind.title)",
                "日期：\(LumiLogic.dateKey(event.date)) \(LumiLogic.hmString(event.date))",
            ]
            let entryCount = event.entries?.count ?? 0
            if entryCount > 0 { lines.append("同时删除：\(entryCount) 条日记") }
            lines.append("删除后无法恢复；系统相册原图不会被删除。")
            return AIApprovalRequest(
                title: "删除日子「\(event.title)」",
                detail: lines.joined(separator: "\n"),
                icon: "trash.fill",
                destructive: true
            )

        case "set_featured_event":
            let rawID = (args["event_id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if rawID.isEmpty {
                return AIApprovalRequest(
                    title: "恢复首页主卡自动挑选",
                    detail: "首页会重新自动展示最近的一个日子。",
                    icon: "wand.and.stars",
                    destructive: false
                )
            }
            if let id = UUID(uuidString: rawID), let event = state.events.first(where: { $0.id == id }) {
                return AIApprovalRequest(
                    title: "设置首页主卡",
                    detail: "把「\(event.title)」设为首页主卡。\n日期：\(LumiLogic.dateKey(event.date)) \(LumiLogic.hmString(event.date))",
                    icon: "rectangle.on.rectangle.angled",
                    destructive: false
                )
            }
            return AIApprovalRequest(
                title: "设置首页主卡",
                detail: "没有找到这个日子。系统不会更改任何数据，确认后只会返回错误。",
                icon: "rectangle.on.rectangle.angled",
                destructive: false
            )

        case "set_sticky_note":
            let text = (args["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty {
                return AIApprovalRequest(
                    title: "清空今日纸条",
                    detail: "首页现在的今日纸条会被清除。",
                    icon: "note.text",
                    destructive: false
                )
            }
            var detail = "把首页的今日纸条改为：\n\(text)"
            if text.count > 160 { detail += "\n\n超过 160 个字符的部分会被截断。" }
            return AIApprovalRequest(title: "更新今日纸条", detail: detail, icon: "note.text", destructive: false)

        case "add_diary_entry":
            let match = aiResolveEvent(args)
            let subject = match?.event.title ?? "未知日子"
            var lines = ["所属日子：\(subject)", "日期：\(aiApprovalWhen(args))"]
            let text = aiApprovalText(args, "text")
            lines.append(text.isEmpty ? "文字：（无）" : "文字：\(aiApprovalShort(text, limit: 220))")
            let photo = aiApprovalText(args, "photo_asset_id")
            if !photo.isEmpty { lines.append("照片：相册照片 \(aiApprovalPhotoID(photo))") }
            return AIApprovalRequest(
                title: "在「\(subject)」添加一条日记",
                detail: lines.joined(separator: "\n"),
                icon: "plus.bubble.fill",
                destructive: false
            )

        case "update_diary_entry":
            let match = aiPreviewDiaryEntry(args)
            let subject = match?.event.title ?? aiApprovalText(args, "or_title")
            var lines: [String] = []
            if let raw = args["text"] as? String {
                let old = match?.entry.text ?? ""
                lines.append("文字：\(aiApprovalShort(old, limit: 70)) → \(aiApprovalShort(raw, limit: 70))")
            }
            if let raw = args["date"] as? String {
                let old = match.map { LumiLogic.dateKey($0.entry.date) } ?? "原值"
                lines.append("日期：\(old) → \(raw)")
            }
            if let raw = args["time"] as? String {
                let old = match.map { LumiLogic.hmString($0.entry.date) } ?? "原值"
                lines.append("时间：\(old) → \(raw)")
            }
            if let value = args["remove_photo"] as? Bool, value {
                lines.append("照片：移除照片引用")
            }
            if let raw = args["photo_asset_id"] as? String {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                lines.append(trimmed.isEmpty ? "照片：移除照片引用" : "照片：改用相册照片 \(aiApprovalPhotoID(trimmed))")
            }
            if lines.isEmpty { lines.append("没有提供可识别的修改项。") }
            return AIApprovalRequest(
                title: "修改「\(subject.isEmpty ? "未知日子" : subject)」的一条日记",
                detail: lines.joined(separator: "\n"),
                icon: "pencil.and.list.clipboard",
                destructive: false
            )

        case "delete_diary_entry":
            let match = aiPreviewDiaryEntry(args)
            let subject = match?.event.title ?? aiApprovalText(args, "or_title")
            var lines: [String] = []
            if let match {
                lines.append("所属日子：\(match.event.title)")
                lines.append("日期：\(LumiLogic.dateKey(match.entry.date)) \(LumiLogic.hmString(match.entry.date))")
                lines.append("文字：\(aiApprovalShort(match.entry.text, limit: 180))")
                if match.entry.photoAssetID != nil || match.entry.photoFileName != nil {
                    lines.append("附带的照片引用也会移除（系统相册原图不会删除）。")
                }
            }
            lines.append("删除后无法恢复。")
            return AIApprovalRequest(
                title: "从「\(subject.isEmpty ? "未知日子" : subject)」删除一条日记",
                detail: lines.joined(separator: "\n"),
                icon: "trash.fill",
                destructive: true
            )

        case "set_photo_note":
            let assetID = aiApprovalText(args, "asset_id")
            let text = aiApprovalText(args, "text")
            let old = state.photoNotes?[assetID]?.text
            var lines = ["照片：\(aiApprovalPhotoID(assetID))"]
            if let old { lines.append("原备注：\(aiApprovalShort(old, limit: 160))") }
            lines.append("新备注：\(aiApprovalShort(text, limit: 300))")
            return AIApprovalRequest(
                title: old == nil ? "给照片添加备注" : "修改照片备注",
                detail: lines.joined(separator: "\n"),
                icon: "note.text",
                destructive: false
            )

        case "delete_photo_note":
            let assetID = aiApprovalText(args, "asset_id")
            let old = state.photoNotes?[assetID]?.text ?? ""
            return AIApprovalRequest(
                title: "删除照片备注",
                detail: "照片：\(aiApprovalPhotoID(assetID))\n备注：\(aiApprovalShort(old, limit: 220))\n\n只会删除拾光里的备注，不会删除系统相册里的照片。",
                icon: "trash.fill",
                destructive: true
            )

        case "create_todo":
            let title = aiApprovalText(args, "title")
            var lines = ["待办：\(title.isEmpty ? "（未填写标题）" : title)"]
            let note = aiApprovalText(args, "note")
            if !note.isEmpty { lines.append("说明：\(aiApprovalShort(note, limit: 180))") }
            let due = aiApprovalText(args, "due_date")
            if !due.isEmpty {
                let time = aiApprovalText(args, "due_time")
                lines.append("截止：\(due) \(time.isEmpty ? "09:00" : time)")
            } else {
                lines.append("截止日期：无")
            }
            if (args["important"] as? Bool) == true { lines.append("重要程度：重要") }
            return AIApprovalRequest(
                title: "新增一件待办",
                detail: lines.joined(separator: "\n"),
                icon: "checklist",
                destructive: false
            )

        case "update_todo":
            let match = aiResolveTodo(args)
            let subject = match?.todo.title ?? aiApprovalText(args, "or_title")
            var lines: [String] = []
            if let raw = args["title"] as? String {
                let new = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                if let old = match?.todo.title { lines.append("标题：\(old) → \(new)") }
                else { lines.append("标题：\(new)") }
            }
            if let raw = args["note"] as? String {
                if let old = match?.todo.note {
                    lines.append("说明：\(aiApprovalShort(old, limit: 80)) → \(aiApprovalShort(raw, limit: 80))")
                } else {
                    lines.append("说明：\(aiApprovalShort(raw, limit: 80))")
                }
            }
            if (args["clear_due"] as? Bool) == true {
                lines.append("截止日期：清除")
            } else if let raw = args["due_date"] as? String {
                let old = match?.todo.dueDate.map { LumiLogic.dateKey($0) + " " + LumiLogic.hmString($0) } ?? "原值"
                let rawTime = aiApprovalText(args, "due_time")
                let effectiveTime = rawTime.isEmpty
                    ? (match?.todo.dueDate.map { LumiLogic.hmString($0) } ?? "09:00")
                    : rawTime
                lines.append("截止日期：\(old) → \(raw) \(effectiveTime)")
            } else if let raw = args["due_time"] as? String {
                let old = match?.todo.dueDate.map { LumiLogic.hmString($0) } ?? "09:00"
                lines.append("截止时间：\(old) → \(raw)")
            }
            if let important = args["important"] as? Bool {
                lines.append("重要：\(important ? "是" : "否")")
            }
            if lines.isEmpty { lines.append("没有提供可识别的修改项。") }
            return AIApprovalRequest(
                title: "修改待办「\(subject.isEmpty ? "未找到的待办" : subject)」",
                detail: lines.joined(separator: "\n"),
                icon: "pencil.and.list.clipboard",
                destructive: false
            )

        case "set_todo_completed":
            let match = aiResolveTodo(args)
            let subject = match?.todo.title ?? aiApprovalText(args, "or_title")
            let completed = (args["completed"] as? Bool) ?? false
            return AIApprovalRequest(
                title: completed ? "完成这件待办？" : "把待办恢复为未完成？",
                detail: "待办：\(subject.isEmpty ? "未找到的待办" : subject)\n" + (completed ? "完成后会记录完成时间，也可随时恢复。" : "完成后会恢复为待办中。"),
                icon: completed ? "checkmark.circle.fill" : "arrow.uturn.backward.circle.fill",
                destructive: false
            )

        case "delete_todo":
            let match = aiResolveTodo(args)
            let subject = match?.todo.title ?? aiApprovalText(args, "or_title")
            var lines = ["待办：\(subject.isEmpty ? "未找到的待办" : subject)"]
            if let due = match?.todo.dueDate {
                lines.append("截止：\(LumiLogic.dateKey(due)) \(LumiLogic.hmString(due))")
            }
            lines.append("删除后无法恢复。")
            return AIApprovalRequest(
                title: "删除这件待办？",
                detail: lines.joined(separator: "\n"),
                icon: "trash.fill",
                destructive: true
            )

        case "create_grade_record":
            let subject = aiApprovalText(args, "subject")
            let titleText = aiApprovalText(args, "title")
            let dateText = aiApprovalText(args, "date")
            let score = aiApprovalNumberValue(args["score"])
            let fullScore = aiApprovalNumberValue(args["full_score"]) ?? 100
            var lines = ["科目：\(subject.isEmpty ? "（未填写）" : subject)"]
            if !titleText.isEmpty { lines.append("名称：\(titleText)") }
            lines.append("日期：\(dateText.isEmpty ? LumiLogic.dateKey(Date()) : dateText)")
            if let score = score {
                lines.append("成绩：\(aiGradeNumberText(score)) / \(aiGradeNumberText(fullScore))")
                if fullScore > 0 { lines.append("得分率：\(String(format: "%.1f%%", score / fullScore * 100))") }
            } else {
                lines.append("得分：（未填写）")
            }
            let note = aiApprovalText(args, "note")
            if !note.isEmpty { lines.append("备注：\(aiApprovalShort(note, limit: 180))") }
            return AIApprovalRequest(
                title: "新增成绩记录",
                detail: lines.joined(separator: "\n"),
                icon: "chart.line.uptrend.xyaxis",
                destructive: false
            )

        case "update_grade_record":
            guard let match = aiResolveGradeRecord(args) else {
                return AIApprovalRequest(
                    title: "修改成绩记录",
                    detail: "没有找到这条成绩记录。系统不会更改任何数据，确认后只会返回错误。",
                    icon: "chart.line.uptrend.xyaxis",
                    destructive: false
                )
            }
            let old = match.record
            var lines = ["原记录：\(old.subject)\(old.title.isEmpty ? "" : " · " + old.title) · \(aiGradeNumberText(old.score))/\(aiGradeNumberText(old.fullScore))"]
            if let raw = args["subject"] as? String { lines.append("科目：\(old.subject) → \(raw.trimmingCharacters(in: .whitespacesAndNewlines))") }
            if let raw = args["title"] as? String { lines.append("名称：\(old.title.isEmpty ? "（无）" : old.title) → \(raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "（无）" : raw.trimmingCharacters(in: .whitespacesAndNewlines))") }
            if args["score"] != nil, !(args["score"] is NSNull) {
                let value = aiApprovalNumberValue(args["score"])
                lines.append("得分：\(aiGradeNumberText(old.score)) → \(value.map { aiGradeNumberText($0) } ?? "（无效）")")
            }
            if args["full_score"] != nil, !(args["full_score"] is NSNull) {
                let value = aiApprovalNumberValue(args["full_score"])
                lines.append("满分：\(aiGradeNumberText(old.fullScore)) → \(value.map { aiGradeNumberText($0) } ?? "（无效）")")
            }
            if let raw = args["date"] as? String { lines.append("日期：\(LumiLogic.dateKey(old.date)) → \(raw.trimmingCharacters(in: .whitespacesAndNewlines))") }
            if let raw = args["note"] as? String { lines.append("备注：\(aiApprovalShort(old.note, limit: 80)) → \(aiApprovalShort(raw, limit: 120))") }
            if lines.count == 1 { lines.append("没有提供可识别的修改项。") }
            return AIApprovalRequest(
                title: "修改成绩记录",
                detail: lines.joined(separator: "\n"),
                icon: "chart.line.uptrend.xyaxis",
                destructive: false
            )

        case "delete_grade_record":
            let match = aiResolveGradeRecord(args)
            var detail = "没有找到这条成绩记录，确认后只会返回错误。"
            if let record = match?.record {
                detail = "科目：\(record.subject)\n名称：\(record.title.isEmpty ? "（无）" : record.title)\n日期：\(LumiLogic.dateKey(record.date))\n成绩：\(aiGradeNumberText(record.score)) / \(aiGradeNumberText(record.fullScore))\n删除后无法恢复。"
            }
            return AIApprovalRequest(
                title: "删除成绩记录",
                detail: detail,
                icon: "trash.fill",
                destructive: true
            )

        case "create_sleep_record":
            let date = aiApprovalText(args, "date")
            var lines = ["日期：\(date.isEmpty ? LumiLogic.dateKey(Date()) : date)"]
            if let total = aiApprovalNumberValue(args["total_minutes"]) {
                lines.append("总时长：\(Int(total.rounded())) 分钟")
            }
            let bedtime = aiApprovalText(args, "bedtime")
            let wake = aiApprovalText(args, "wake_time")
            if !bedtime.isEmpty { lines.append("入睡：\(bedtime)") }
            if !wake.isEmpty { lines.append("起床：\(wake)") }
            if let quality = aiApprovalNumberValue(args["quality"]) {
                lines.append("质量：\(Int(quality.rounded())) 星")
            }
            let stages = [
                ("deep_minutes", "深睡"), ("light_minutes", "浅睡"),
                ("rem_minutes", "快速眼动"), ("awake_minutes", "清醒"),
            ]
            for (key, label) in stages {
                if let value = aiApprovalNumberValue(args[key]) {
                    lines.append("\(label)：\(Int(value.rounded())) 分钟")
                }
            }
            if let count = aiApprovalNumberValue(args["wake_count"]) {
                lines.append("半夜醒了：\(Int(count.rounded())) 次")
            }
            let periods = aiApprovalText(args, "awake_periods")
            if !periods.isEmpty { lines.append("醒着的时间段：\(aiApprovalShort(periods, limit: 120))") }
            let note = aiApprovalText(args, "note")
            if !note.isEmpty { lines.append("备注：\(aiApprovalShort(note, limit: 180))") }
            lines.append("确认后才会写入睡眠记录。")
            return AIApprovalRequest(
                title: "新增睡眠记录",
                detail: lines.joined(separator: "\n"),
                icon: "moon.stars.fill",
                destructive: false
            )

        case "control_timer":
            let action = aiApprovalText(args, "action")
            let mode = state.timer.mode.title
            let clock = LumiLogic.clockString(max(0, currentRemaining))
            switch action {
            case "start", "resume":
                return AIApprovalRequest(
                    title: "开始「\(mode)」计时",
                    detail: "将从剩余 \(clock) 开始（或继续）。达到时间后会按你的设置响起提示音。",
                    icon: "play.fill",
                    destructive: false
                )
            case "pause":
                return AIApprovalRequest(
                    title: "暂停「\(mode)」计时",
                    detail: "当前剩余 \(clock) 会被保留，之后可以继续。",
                    icon: "pause.fill",
                    destructive: false
                )
            case "reset":
                return AIApprovalRequest(
                    title: "重置本轮计时",
                    detail: "当前的「\(mode)」计时会恢复完整时长，本轮不会写入专注记录。",
                    icon: "arrow.counterclockwise",
                    destructive: false
                )
            case "skip":
                return AIApprovalRequest(
                    title: "跳过当前计时",
                    detail: "将跳过当前的「\(mode)」并切换到下一段，本轮不会写入专注记录。",
                    icon: "forward.fill",
                    destructive: false
                )
            case "set_mode":
                let raw = aiApprovalText(args, "mode")
                let target = TimerMode(rawValue: raw)?.title ?? raw
                return AIApprovalRequest(
                    title: "切换计时模式",
                    detail: target.isEmpty ? "没有提供目标模式。" : "计时模式将切换为「\(target)」。",
                    icon: "timer",
                    destructive: false
                )
            default:
                return AIApprovalRequest(
                    title: "操作专注计时",
                    detail: "未识别的操作：\(action.isEmpty ? "（空）" : action)",
                    icon: "timer",
                    destructive: false
                )
            }

        case "update_settings":
            var lines: [String] = []
            if let value = args["focus_minutes"] { lines.append("专注时长：\(value) 分钟") }
            if let value = args["short_minutes"] { lines.append("短休时长：\(value) 分钟") }
            if let value = args["long_minutes"] { lines.append("长休时长：\(value) 分钟") }
            if let value = args["cycles"] { lines.append("专注轮数：\(value) 轮") }
            if let value = args["auto_next"] as? Bool { lines.append("自动开始下一段：\(value ? "开启" : "关闭")") }
            if let value = args["sound"] as? Bool { lines.append("完成提示音：\(value ? "开启" : "关闭")") }
            if let value = args["notifications"] as? Bool { lines.append("提醒通知：\(value ? "开启" : "关闭")") }
            if let value = args["haptics"] as? Bool { lines.append("触感反馈：\(value ? "开启" : "关闭")") }
            if let raw = args["appearance"] as? String {
                lines.append("外观：\(LumiAppearance(rawValue: raw)?.title ?? raw)")
            }
            if let raw = args["accent_hex"] as? String {
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                lines.append("强调色：\(trimmed.isEmpty ? "恢复默认蔷薇色" : trimmed)")
            }
            if let raw = args["font_choice"] as? String {
                lines.append("字体：\(LumiFontChoice(rawValue: raw)?.title ?? raw)")
            }
            if let raw = args["chime_style"] as? String {
                lines.append("提示音：\(LumiChimeStyle(rawValue: raw)?.title ?? raw)")
            }
            if let raw = args["hot_feed"] as? String {
                lines.append("热点来源：\(LumiHotFeed(rawValue: raw)?.title ?? raw)")
            }
            if let value = args["hot_enabled"] as? Bool { lines.append("今日热点：\(value ? "开启" : "关闭")") }
            if let raw = args["language"] as? String {
                lines.append("界面语言：\(LumiLanguage(rawValue: raw)?.title ?? raw)")
            }
            if lines.isEmpty { lines.append("没有提供可识别的设置项。") }
            return AIApprovalRequest(
                title: "更新拾光设置",
                detail: lines.joined(separator: "\n"),
                icon: "slider.horizontal.3",
                destructive: false
            )

        case "set_focus_stat":
            let date = aiApprovalText(args, "date")
            let old = state.stats[date] ?? DayStat()
            var lines = ["日期：\(date.isEmpty ? "（未填写）" : date)"]
            if let value = args["sessions"] {
                lines.append("专注次数：\(old.sessions) → \(value)")
            }
            if let value = args["focus_minutes"] {
                lines.append("专注时长：\(aiApprovalMinutes(old.focusSeconds)) → \(value) 分钟")
            }
            if lines.count == 1 { lines.append("没有提供要修改的统计项。") }
            return AIApprovalRequest(
                title: "修改专注记录",
                detail: lines.joined(separator: "\n"),
                icon: "chart.bar.fill",
                destructive: false
            )

        case "delete_focus_stat":
            let date = aiApprovalText(args, "date")
            let old = state.stats[date]
            var detail = "日期：\(date.isEmpty ? "（未填写）" : date)"
            if let old {
                detail += "\n将删除：\(old.sessions) 次专注、\(aiApprovalMinutes(old.focusSeconds)) 分钟记录。"
            } else {
                detail += "\n这一天目前没有专注记录。"
            }
            detail += "\n删除后无法恢复。"
            return AIApprovalRequest(
                title: "删除这一天的专注记录",
                detail: detail,
                icon: "trash.fill",
                destructive: true
            )

        case "reset_all_data":
            let diaryCount = state.events.reduce(0) { $0 + (($1.entries)?.count ?? 0) }
            let lines = [
                "将清空：\(state.events.count) 个日子、\(diaryCount) 条日记、\((state.photoNotes ?? [:]).count) 条照片备注、\(todos.count) 件待办、\(state.stats.count) 天专注统计。",
                "首页主卡、今日纸条、强调色、字体、语言、专注时长等设置会恢复初始状态。",
                "删除后无法恢复；系统相册原图、DeepSeek API Key、锁屏密码和面容 ID 不受影响。",
                "小光的聊天记录不会被清空。",
            ]
            return AIApprovalRequest(
                title: "恢复拾光初始状态",
                detail: lines.joined(separator: "\n"),
                icon: "exclamationmark.triangle.fill",
                destructive: true
            )

        default:
            return AIApprovalRequest(
                title: "小光请求修改数据",
                detail: "操作：\(name)",
                icon: "exclamationmark.triangle.fill",
                destructive: true
            )
        }
    }

    private func aiPreviewDiaryEntry(_ args: [String: Any]) -> (event: DayEvent, entry: DiaryEntry)? {
        guard let match = aiResolveEvent(args),
              let raw = args["entry_id"] as? String,
              let id = UUID(uuidString: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              let entry = match.event.entries?.first(where: { $0.id == id }) else { return nil }
        return (match.event, entry)
    }
}

private func aiApprovalText(_ args: [String: Any], _ key: String) -> String {
    guard let raw = args[key] as? String else { return "" }
    return raw.trimmingCharacters(in: .whitespacesAndNewlines)
}

private func aiApprovalShort(_ text: String, limit: Int = 90) -> String {
    let oneLine = text.replacingOccurrences(of: "\n", with: " ")
    if oneLine.isEmpty { return "（空）" }
    if oneLine.count <= limit { return oneLine }
    return String(oneLine.prefix(limit)) + "…"
}

private func aiApprovalWhen(_ args: [String: Any]) -> String {
    let date = aiApprovalText(args, "date")
    let time = aiApprovalText(args, "time")
    if date.isEmpty && time.isEmpty { return "现在" }
    return [date, time].filter { !$0.isEmpty }.joined(separator: " ")
}

private func aiApprovalPhotoID(_ id: String) -> String {
    if id.isEmpty { return "（未填写）" }
    return "…" + String(id.suffix(16))
}

private func aiApprovalMinutes(_ seconds: Int) -> String {
    let minutes = Double(seconds) / 60.0
    if minutes.rounded() == minutes { return String(Int(minutes)) }
    return String(format: "%.1f", minutes)
}

private func aiApprovalNumberValue(_ value: Any?) -> Double? {
    if let number = value as? NSNumber { return number.doubleValue }
    if let raw = value as? String, let parsed = Double(raw.trimmingCharacters(in: .whitespacesAndNewlines)) {
        return parsed
    }
    return nil
}
