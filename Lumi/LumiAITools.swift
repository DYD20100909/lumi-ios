import Foundation

/// The local half of 小光's tool calling. Reads go straight to the model;
/// every mutating tool is routed through `runAIToolCall`, which asks the
/// person in the chat for explicit approval before calling these methods.
/// The executors use the same LumiStore operations as a tap in the UI, so
/// validation, persistence, widgets, notifications and Live Activity stay in
/// sync.
extension LumiStore {
    func aiToolDefinitions() -> [[String: Any]] {
        let kinds = EventKind.allCases.map(\.rawValue)
        let categories = LumiEventCategory.allCases.map(\.rawValue)
        let colors = LumiColor.allCases.map(\.rawValue)
        let appearances = LumiAppearance.allCases.map(\.rawValue)
        let fonts = LumiFontChoice.allCases.map(\.rawValue)
        let chimes = LumiChimeStyle.allCases.map(\.rawValue)
        let feeds = LumiHotFeed.allCases.map(\.rawValue)
        let languages = LumiLanguage.allCases.map(\.rawValue)
        let modes = TimerMode.allCases.map(\.rawValue)
        let eventReference = aiStringProperty("已有日子的 UUID，优先使用它，避免同名歧义。")
        let titleReference = aiStringProperty("已有日子的标题；只有不知道 event_id 时才用它。")

        return [
            aiFunction(
                "get_app_overview",
                "读取拾光的整体状态：当前本地时间、日子/日记/照片备注/专注记录数量、主卡、今日纸条、计时器和联网数据摘要。完整内容继续调用 list_events、get_settings、list_focus_history、get_timer、list_photo_notes。",
                properties: [:]
            ),
            aiFunction(
                "list_events",
                "读取全部日子与纪念日的完整结构化数据，包括每一条日记（entry_id、文字、日期、所引用的相册照片 ID）。",
                properties: [:]
            ),
            aiFunction(
                "get_event",
                "读取一个日子的完整数据，包含全部日记和照片引用。更改任何日子之前先用 list_events 或本工具取得准确的 event_id。",
                properties: ["event_id": aiStringProperty("日子的 UUID。")],
                required: ["event_id"]
            ),
            aiFunction(
                "get_settings",
                "读取小光可见的全部设置：专注时长与轮数、自动开始、声音、提醒、触感、外观、字体、强调色、提示音、语言、热点设置。也会返回锁屏密码/面容 ID 是否开启的只读状态。",
                properties: [:]
            ),
            aiFunction(
                "list_focus_history",
                "读取所有日期的专注统计（专注次数与秒数）。",
                properties: [:]
            ),
            aiFunction(
                "get_timer",
                "读取当前专注/休息计时器的模式、运行状态、剩余秒数和轮次。",
                properties: [:]
            ),
            aiFunction(
                "list_photo_notes",
                "读取所有照片私有备注。asset_id 是系统相册照片的本地标识，可用来修改对应备注。",
                properties: [:]
            ),
            aiFunction(
                "list_todos",
                "读取待办事项的完整列表：标题、备注、截止日期与时间、是否完成、重要程度、创建和完成时间。",
                properties: [:]
            ),
            aiFunction(
                "list_grade_records",
                "读取全部成绩记录的完整列表：record_id、日期、科目、考试/作业名称、得分、满分、得分率与备注。修改或删除成绩前先用本工具取得准确的 record_id。",
                properties: [:]
            ),
            aiFunction(
                "list_sleep_records",
                "读取全部睡眠记录：日期、入睡和起床时间、时长、质量 1–5 星、深睡/浅睡/REM/清醒分钟数、由本机计算的参考睡眠评分（可能为空）与备注。用户请小光分析睡眠或睡眠评分时，先用本工具取得真实数据，再基于这些数据分析。",
                properties: [:]
            ),
            aiFunction(
                "create_sleep_record",
                "新增一条睡眠记录。用户明确要求代记，或从手表/手环的睡眠截图读数后确认时使用。可用 date+total_minutes（只知道总时长时，按该日期 07:00 起床估算时刻）或 bedtime+wake_time（本地日期时间 YYYY-MM-DDTHH:MM）。深睡、浅睡、快速眼动、清醒分钟数，半夜醒了几次、醒着的时间段、质量和备注都是可选的；截图里看不清或没有的数字不要编造。调用后系统会自动弹确认卡片。",
                properties: [
                    "date": aiStringProperty("睡眠日期 YYYY-MM-DD；只在不提供 bedtime/wake_time 时使用，默认今天。"),
                    "total_minutes": aiNumberProperty("总时长（分钟），1–1440；截图只有总时长时使用。"),
                    "bedtime": aiStringProperty("入睡本地日期时间 YYYY-MM-DDTHH:MM，可省略。"),
                    "wake_time": aiStringProperty("起床本地日期时间 YYYY-MM-DDTHH:MM，可省略。"),
                    "quality": aiIntegerProperty("睡眠质量 1–5 星；没说不填，默认 3。"),
                    "deep_minutes": aiIntegerProperty("深睡分钟数，0–1440，可选。"),
                    "light_minutes": aiIntegerProperty("浅睡分钟数，0–1440，可选。"),
                    "rem_minutes": aiIntegerProperty("快速眼动分钟数，0–1440，可选。"),
                    "awake_minutes": aiIntegerProperty("清醒分钟数，0–1440，可选。"),
                    "wake_count": aiIntegerProperty("半夜醒了几次，0–99，可选。"),
                    "awake_periods": aiStringProperty("醒着的时间段，例如 03:10-03:40、05:20，最多 120 字；可省略。"),
                    "note": aiStringProperty("备注，可省略，最多 500 字。"),
                ]
            ),
            aiFunction(
                "create_grade_record",
                "新增一条成绩记录。用户说『帮我记成绩 / 录入成绩 / 小光代记』时使用。subject 是科目，score 是得分；full_score 是满分，用户没说明时用 100；date 是本地 YYYY-MM-DD，用户没说明时用今天。调用后系统会自动弹确认卡片，用户点确认才算完成。",
                properties: [
                    "subject": aiStringProperty("科目，例如：数学。最多 60 个字符。"),
                    "title": aiStringProperty("考试或作业名称，可省略。最多 80 个字符。"),
                    "score": aiNumberProperty("得分，不能小于 0，也不能超过满分。可以带小数。"),
                    "full_score": aiNumberProperty("满分，必须大于 0；省略默认 100。"),
                    "date": aiStringProperty("本地日期 YYYY-MM-DD；省略表示今天。"),
                    "note": aiStringProperty("备注，可省略，最多 500 个字符。"),
                ],
                required: ["subject", "score"]
            ),
            aiFunction(
                "update_grade_record",
                "修改已有成绩记录。用 record_id 精准定位，只填需要改的字段。改完后的得分必须在 0 到满分之间。调用后系统会自动弹确认卡片。",
                properties: [
                    "record_id": aiStringProperty("已有成绩记录的 UUID，先调用 list_grade_records 取得。"),
                    "subject": aiStringProperty("新的科目，最多 60 个字符。"),
                    "title": aiStringProperty("新的考试或作业名称；空字符串表示清空。"),
                    "score": aiNumberProperty("新的得分。"),
                    "full_score": aiNumberProperty("新的满分，必须大于 0。"),
                    "date": aiStringProperty("新的本地日期 YYYY-MM-DD。"),
                    "note": aiStringProperty("新的备注；空字符串表示清空。"),
                ],
                required: ["record_id"]
            ),
            aiFunction(
                "delete_grade_record",
                "永久删除一条成绩记录。只有用户明确要求删除时才调用。用 record_id 精准定位。调用后系统会自动弹确认卡片。",
                properties: ["record_id": aiStringProperty("要删除的成绩记录 UUID。")],
                required: ["record_id"]
            ),
            aiFunction(
                "calculate_days",
                "准确计算两个公历日期相隔的日历天数，计算日期差时优先使用，不要心算。",
                properties: [
                    "from_date": aiStringProperty("YYYY-MM-DD"),
                    "to_date": aiStringProperty("YYYY-MM-DD"),
                ],
                required: ["from_date", "to_date"]
            ),
            aiFunction(
                "create_event",
                "在拾光里新建一个倒数日或纪念日。用户说『帮我记下 / 创建 / 加一个日子』时使用。日期用本地 YYYY-MM-DD，时间 HH:MM（没指定时间用 00:00）；颜色可选十二种预设，也可传 custom_color_hex 自定义。调用后系统会自动弹确认卡片，用户点确认才算完成。",
                properties: [
                    "title": aiStringProperty("简洁的日子名称，最多 60 个字符。"),
                    "type": aiStringProperty("countdown=倒数日，anniversary=纪念日（纪念日起点日从现在开始计年）。", values: kinds),
                    "date": aiStringProperty("本地日期 YYYY-MM-DD。每年重复的倒数日要换算到下一次日期。"),
                    "time": aiStringProperty("本地时间 HH:MM，可省略，默认 00:00。"),
                    "note": aiStringProperty("备注，最多 180 个字符。"),
                    "category": aiStringProperty("分类。", values: categories),
                    "color": aiStringProperty("预设颜色，默认 rose。", values: colors),
                    "custom_color_hex": aiStringProperty("#RRGGBB 自定义颜色；可选，会覆盖预设颜色。"),
                    "strong_reminder": aiBooleanProperty("是否在 14/7/5/3/2/1 天前及当天提醒。"),
                    "annual": aiBooleanProperty("是否为每年循环的倒数日，例如新年或生日。"),
                ],
                required: ["title", "type", "date"]
            ),
            aiFunction(
                "update_event",
                "修改已有日子。使用 event_id 或 or_title 定位；只填需要修改的字段，其他内容保持不变。改日期时间时日期和时间都按新值提供；只改时间时日期沿用原日期。要改日记内容请用 update_diary_entry。调用后系统会自动弹确认卡片。",
                properties: [
                    "event_id": eventReference,
                    "or_title": titleReference,
                    "title": aiStringProperty("新的名称，最多 60 个字符。"),
                    "type": aiStringProperty("新的类型。", values: kinds),
                    "date": aiStringProperty("新的本地日期 YYYY-MM-DD。"),
                    "time": aiStringProperty("新的本地时间 HH:MM。"),
                    "note": aiStringProperty("新的备注，最多 180 个字符；空字符串表示清空。"),
                    "category": aiStringProperty("新的分类。", values: categories),
                    "color": aiStringProperty("新的预设颜色；选择预设会清除自定义颜色（除非同时提供 custom_color_hex）。", values: colors),
                    "custom_color_hex": aiStringProperty("#RRGGBB 自定义颜色；空字符串表示清除自定义颜色。"),
                    "strong_reminder": aiBooleanProperty("是否开启强提醒。"),
                    "annual": aiBooleanProperty("是否为每年循环的倒数日。"),
                ]
            ),
            aiFunction(
                "delete_event",
                "永久删除一个日子，同时删除它名下的全部日记；App 内本地保存的照片副本也会被移除（系统相册原图不受影响）。只有用户明确要求删除时才调用。调用后系统会自动弹确认卡片。",
                properties: ["event_id": aiStringProperty("要删除的日子的 UUID。")],
                required: ["event_id"]
            ),
            aiFunction(
                "add_diary_entry",
                "给一个已有日子新增一条照片日记。至少提供 text 或 photo_asset_id 之一。photo_asset_id 只能使用当前数据里已经存在的相册照片 ID，不要编造。日期和时间省略时用当前时刻。调用后系统会自动弹确认卡片。",
                properties: [
                    "event_id": eventReference,
                    "or_title": titleReference,
                    "text": aiStringProperty("日记文字。"),
                    "date": aiStringProperty("这条日记的本地日期 YYYY-MM-DD，可省略（默认今天）。"),
                    "time": aiStringProperty("这条日记的本地时间 HH:MM，可省略（默认当前时间）。"),
                    "photo_asset_id": aiStringProperty("可选：引用一条已经存在的系统相册照片（把照片日记里的 photo_asset_id 原样传入）。"),
                ]
            ),
            aiFunction(
                "update_diary_entry",
                "修改已有的一条照片日记：文字、日期、时间，或改用它引用的相册照片。用 event_id/or_title 与 entry_id 定位。只填需要改的字段。调用后系统会自动弹确认卡片。",
                properties: [
                    "event_id": eventReference,
                    "or_title": titleReference,
                    "entry_id": aiStringProperty("日记条目的 UUID。"),
                    "text": aiStringProperty("新的日记文字；空字符串表示清空文字（必须仍有照片）。"),
                    "date": aiStringProperty("新的本地日期 YYYY-MM-DD。"),
                    "time": aiStringProperty("新的本地时间 HH:MM。"),
                    "photo_asset_id": aiStringProperty("新引用的相册照片 ID；空字符串表示移除照片。"),
                    "remove_photo": aiBooleanProperty("true 表示移除这条日记的照片引用。"),
                ],
                required: ["entry_id"]
            ),
            aiFunction(
                "delete_diary_entry",
                "从某一天删除一条日记。只有用户明确要求删除时才调用。如果那是 App 内保存的照片副本，也会一并移除；系统相册原图不会被删除。调用后系统会自动弹确认卡片。",
                properties: [
                    "event_id": eventReference,
                    "or_title": titleReference,
                    "entry_id": aiStringProperty("要删除的日记条目 UUID。"),
                ],
                required: ["entry_id"]
            ),
            aiFunction(
                "set_featured_event",
                "把某个已有日子设为首页主卡。event_id 传空字符串表示恢复自动挑选。调用后系统会自动弹确认卡片。",
                properties: ["event_id": aiStringProperty("要设为主卡的 UUID；空字符串表示恢复自动挑选。")],
                required: ["event_id"]
            ),
            aiFunction(
                "set_sticky_note",
                "修改首页今日纸条，最多 160 个字符；空字符串清空。调用后系统会自动弹确认卡片。",
                properties: ["text": aiStringProperty("新的纸条文字，最多 160 个字符；空字符串表示清空。")],
                required: ["text"]
            ),
            aiFunction(
                "set_photo_note",
                "为某张系统相册照片新建或修改私有备注（备注只保存在拾光里，不会写回相册）。asset_id 必须是 list_photo_notes 或日记数据里出现的真实照片 ID。调用后系统会自动弹确认卡片。",
                properties: [
                    "asset_id": aiStringProperty("照片的相册本地标识。"),
                    "text": aiStringProperty("备注内容，最多 1000 个字符。"),
                ],
                required: ["asset_id", "text"]
            ),
            aiFunction(
                "delete_photo_note",
                "删除某张照片的私有备注，不会删除照片本身。调用后系统会自动弹确认卡片。",
                properties: ["asset_id": aiStringProperty("照片的相册本地标识。")],
                required: ["asset_id"]
            ),
            aiFunction(
                "create_todo",
                "新增一件待办事项。title 必填；due_date/due_time 可选，due_time 省略时默认 09:00；important=true 会把待办标为重要。调用后系统会自动弹确认卡片。",
                properties: [
                    "title": aiStringProperty("待办标题，最多 80 个字符。"),
                    "note": aiStringProperty("补充说明，最多 500 个字符，可省略。"),
                    "due_date": aiStringProperty("截止日期，本地 YYYY-MM-DD，可省略表示不设日期。"),
                    "due_time": aiStringProperty("截止时间 HH:MM，可省略；只在有 due_date 时使用。"),
                    "important": aiBooleanProperty("是否标为重要。"),
                ],
                required: ["title"]
            ),
            aiFunction(
                "update_todo",
                "修改待办事项。用 todo_id 定位，或仅在标题唯一时用 or_title；只填要改的字段。clear_due=true 可清除截止日。调用后系统会自动弹确认卡片。",
                properties: [
                    "todo_id": aiStringProperty("已有待办的 UUID，优先使用。"),
                    "or_title": aiStringProperty("已有待办的完整标题；仅当标题唯一时使用。"),
                    "title": aiStringProperty("新的标题。"),
                    "note": aiStringProperty("新的补充说明；空字符串可清空。"),
                    "due_date": aiStringProperty("新的截止日期 YYYY-MM-DD。"),
                    "due_time": aiStringProperty("新的截止时间 HH:MM。"),
                    "clear_due": aiBooleanProperty("true 表示清除截止日期和时间。"),
                    "important": aiBooleanProperty("是否标为重要。"),
                ]
            ),
            aiFunction(
                "set_todo_completed",
                "把一件待办标记为已完成，或恢复为待办。用 todo_id 定位，或仅在标题唯一时用 or_title。调用后系统会自动弹确认卡片。",
                properties: [
                    "todo_id": aiStringProperty("待办的 UUID，优先使用。"),
                    "or_title": aiStringProperty("待办的完整标题；仅当标题唯一时使用。"),
                    "completed": aiBooleanProperty("true=完成，false=恢复为待办。"),
                ],
                required: ["completed"]
            ),
            aiFunction(
                "delete_todo",
                "永久删除一件待办事项。只有用户明确要求删除时才调用。调用后系统会自动弹确认卡片。",
                properties: [
                    "todo_id": aiStringProperty("要删除的待办 UUID。"),
                    "or_title": aiStringProperty("待办的完整标题；仅当标题唯一时使用。"),
                ]
            ),
            aiFunction(
                "control_timer",
                "控制专注计时器。action 可选 start（或 resume）、pause、reset、skip、set_mode；set_mode 必须同时给 mode，而且只能在计时未运行时切换。切换模式不会伪造专注记录。调用后系统会自动弹确认卡片。",
                properties: [
                    "action": aiStringProperty("start/resume=开始或继续，pause=暂停，reset=重置本轮，skip=跳过当前一段，set_mode=切换模式。", values: ["start", "resume", "pause", "reset", "skip", "set_mode"]),
                    "mode": aiStringProperty("只给 set_mode 使用。", values: modes),
                ],
                required: ["action"]
            ),
            aiFunction(
                "update_settings",
                "修改拾光设置。可改专注/短休/长休分钟数、轮数、自动开始、声音、提醒、触感、外观、强调色、字体、提示音、语言和热点设置，只填要改的字段。改专注时长时尊重 1-120 / 1-60 / 1-120 分钟与 2-8 轮的范围。调用后系统会自动弹确认卡片。锁屏密码、面容 ID、API Key 不在这里也不可被修改。",
                properties: [
                    "focus_minutes": aiIntegerProperty("专注时长，1-120 分钟。"),
                    "short_minutes": aiIntegerProperty("短休时长，1-60 分钟。"),
                    "long_minutes": aiIntegerProperty("长休时长，1-120 分钟。"),
                    "cycles": aiIntegerProperty("几轮专注后长休，2-8 轮。"),
                    "auto_next": aiBooleanProperty("是否自动开始下一段。"),
                    "sound": aiBooleanProperty("计时结束时是否播放提示音。"),
                    "notifications": aiBooleanProperty("是否启用日子与计时提醒（系统可能随后询问通知权限）。"),
                    "haptics": aiBooleanProperty("是否启用触感反馈。"),
                    "appearance": aiStringProperty("外观。", values: appearances),
                    "accent_hex": aiStringProperty("强调色 #RRGGBB；空字符串表示恢复默认蔷薇色。"),
                    "font_choice": aiStringProperty("界面字体。", values: fonts),
                    "chime_style": aiStringProperty("提示音风格。", values: chimes),
                    "hot_feed": aiStringProperty("今日热点来源。", values: feeds),
                    "hot_enabled": aiBooleanProperty("是否启用今日热点。"),
                    "language": aiStringProperty("界面语言。", values: languages),
                ]
            ),
            aiFunction(
                "set_focus_stat",
                "修改某一天的历史专注统计。sessions=专注次数，focus_minutes=专注分钟数；只填需要改的数字。用于用户明确要求修正专注记录时。调用后系统会自动弹确认卡片。",
                properties: [
                    "date": aiStringProperty("统计的本地日期 YYYY-MM-DD。"),
                    "sessions": aiIntegerProperty("新的专注次数（非负整数）。"),
                    "focus_minutes": aiIntegerProperty("新的专注分钟数（非负整数）。"),
                ],
                required: ["date"]
            ),
            aiFunction(
                "delete_focus_stat",
                "删除某一天的历史专注统计。只有用户明确要求删除时调用。调用后系统会自动弹确认卡片。",
                properties: ["date": aiStringProperty("要删除的统计日期 YYYY-MM-DD。")],
                required: ["date"]
            ),
            aiFunction(
                "reset_all_data",
                "把拾光恢复到最初的示例状态：清空全部日子、日记、照片备注、待办、专注统计与首页内容，并恢复默认设置。只可在用户明确要求清空全部拾光数据时使用，绝不可用来清空聊天记录。聊天记录只能由界面按钮管理。锁屏密码、面容 ID 和 API Key 不受影响。调用后系统会自动弹确认卡片。",
                properties: [:]
            ),
        ]
    }

    /// Mutating tool names. These are the only cases allowed to go through the
    /// confirmation gate. Unknown names are rejected by `performAIToolCall`.
    func aiToolRequiresConfirmation(_ name: String) -> Bool {
        [
            "create_event", "update_event", "delete_event",
            "add_diary_entry", "update_diary_entry", "delete_diary_entry",
            "set_featured_event", "set_sticky_note",
            "set_photo_note", "delete_photo_note",
            "create_todo", "update_todo", "set_todo_completed", "delete_todo",
            "create_grade_record", "update_grade_record", "delete_grade_record",
            "create_sleep_record",
            "control_timer", "update_settings",
            "set_focus_stat", "delete_focus_stat", "reset_all_data",
        ].contains(name)
    }

    /// Called by the chat loop for every tool call. Confirmation is enforced
    /// here (not in the model prompt) so the user is protected even if the
    /// model forgets to ask or tries to call a mutating tool directly.
    func runAIToolCall(name: String, argumentsJSON: String) async -> String {
        if !aiToolRequiresConfirmation(name) {
            return performAIToolCall(name: name, argumentsJSON: argumentsJSON)
        }
        let args = aiArguments(argumentsJSON)
        let request = aiApprovalRequest(name: name, args: args)
        let approved = await requestAIPendingApproval(request)
        guard approved else {
            return aiJSONResult(ok: false, message: "用户取消了这次操作，没有做任何更改。不要声称已经完成或已执行。")
        }
        return performAIToolCall(name: name, argumentsJSON: argumentsJSON)
    }

    func performAIToolCall(name: String, argumentsJSON: String) -> String {
        let args = aiArguments(argumentsJSON)
        switch name {
        case "create_event": return aiCreateEvent(args)
        case "update_event": return aiUpdateEvent(args)
        case "delete_event": return aiDeleteEvent(args)
        case "add_diary_entry": return aiAddDiaryEntry(args)
        case "update_diary_entry": return aiUpdateDiaryEntry(args)
        case "delete_diary_entry": return aiDeleteDiaryEntry(args)
        case "set_featured_event": return aiSetFeatured(args)
        case "set_sticky_note": return aiSetSticky(args)
        case "set_photo_note": return aiSetPhotoNote(args)
        case "delete_photo_note": return aiDeletePhotoNote(args)
        case "list_todos": return aiListTodos()
        case "create_todo": return aiCreateTodo(args)
        case "update_todo": return aiUpdateTodo(args)
        case "set_todo_completed": return aiSetTodoCompleted(args)
        case "delete_todo": return aiDeleteTodo(args)
        case "control_timer": return aiControlTimer(args)
        case "update_settings": return aiUpdateSettings(args)
        case "set_focus_stat": return aiSetFocusStat(args)
        case "delete_focus_stat": return aiDeleteFocusStat(args)
        case "reset_all_data": return aiResetAllData()
        case "calculate_days": return aiCalculateDays(args)
        case "list_events": return aiListEvents()
        case "get_event": return aiGetEvent(args)
        case "get_app_overview": return aiAppOverview()
        case "get_settings": return aiGetSettings()
        case "list_focus_history": return aiListFocusHistory()
        case "get_timer": return aiGetTimer()
        case "list_photo_notes": return aiListPhotoNotes()
        case "list_grade_records": return aiListGradeRecords()
        case "list_sleep_records": return aiListSleepRecords()
        case "create_sleep_record": return aiCreateSleepRecord(args)
        case "create_grade_record": return aiCreateGradeRecord(args)
        case "update_grade_record": return aiUpdateGradeRecord(args)
        case "delete_grade_record": return aiDeleteGradeRecord(args)
        default: return aiJSONResult(ok: false, message: "未知工具：\(name)")
        }
    }

    // MARK: - Schema + JSON helpers

    private func aiFunction(
        _ name: String,
        _ description: String,
        properties: [String: Any],
        required: [String] = []
    ) -> [String: Any] {
        var parameters: [String: Any] = ["type": "object", "properties": properties]
        if !required.isEmpty { parameters["required"] = required }
        return [
            "type": "function",
            "function": [
                "name": name,
                "description": description,
                "parameters": parameters,
            ],
        ]
    }

    private func aiStringProperty(_ description: String, values: [String]? = nil) -> [String: Any] {
        var property: [String: Any] = ["type": "string", "description": description]
        if let values { property["enum"] = values }
        return property
    }

    private func aiBooleanProperty(_ description: String) -> [String: Any] {
        ["type": "boolean", "description": description]
    }

    private func aiIntegerProperty(_ description: String) -> [String: Any] {
        ["type": "integer", "description": description]
    }

    private func aiNumberProperty(_ description: String) -> [String: Any] {
        ["type": "number", "description": description]
    }

    private func aiArguments(_ json: String) -> [String: Any] {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let args = object as? [String: Any] else { return [:] }
        return args
    }

    private func aiJSONResult(ok: Bool, message: String, payload: [String: Any] = [:]) -> String {
        var value = payload
        value["ok"] = ok
        value["message"] = message
        guard JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value),
              let text = String(data: data, encoding: .utf8) else {
            return ok ? "{\"ok\":true}" : "{\"ok\":false}"
        }
        return text
    }

    private func aiTrimmed(_ value: Any?) -> String? {
        guard let raw = value as? String else { return nil }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func aiIntValue(_ value: Any?) -> Int? {
        if let value = value as? Int { return value }
        if let number = value as? NSNumber { return number.intValue }
        return nil
    }

    private func aiDoubleValue(_ value: Any?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        if let raw = value as? String, let parsed = Double(raw.trimmingCharacters(in: .whitespacesAndNewlines)) {
            return parsed
        }
        return nil
    }

    private func aiNormalizeHex(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
        guard digits.count == 6, Int(digits, radix: 16) != nil else { return nil }
        return "#" + digits.uppercased()
    }

    private func aiSnippet(_ text: String, limit: Int = 90) -> String {
        let oneLine = text.replacingOccurrences(of: "\n", with: " ")
        if oneLine.count <= limit { return oneLine.isEmpty ? "（空）" : oneLine }
        return String(oneLine.prefix(limit)) + "…"
    }

    /// Resolve a day by UUID first and fall back to an exact title match.
    func aiResolveEvent(_ args: [String: Any]) -> (index: Int, event: DayEvent)? {
        // A stale event_id must fail instead of silently falling through to a
        // different same-titled day. Title lookup is only allowed when no ID
        // field was supplied, and only when the match is unique.
        if let rawID = args["event_id"] as? String {
            let cleaned = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty, let id = UUID(uuidString: cleaned),
                  let index = state.events.firstIndex(where: { $0.id == id }) else { return nil }
            return (index, state.events[index])
        }
        if let title = aiTrimmed(args["or_title"]), !title.isEmpty {
            let matches = state.events.enumerated().filter {
                $0.element.title.localizedCaseInsensitiveCompare(title) == .orderedSame
            }
            guard matches.count == 1, let match = matches.first else { return nil }
            return (match.offset, match.element)
        }
        return nil
    }

    private func aiResolveDiaryEntry(_ args: [String: Any]) -> (event: DayEvent, entry: DiaryEntry)? {
        guard let match = aiResolveEvent(args),
              let rawID = args["entry_id"] as? String,
              let entryID = UUID(uuidString: rawID.trimmingCharacters(in: .whitespacesAndNewlines)),
              let entry = match.event.entries?.first(where: { $0.id == entryID }) else { return nil }
        return (match.event, entry)
    }

    // MARK: - Read tools

    private func aiEventDictionary(_ event: DayEvent, now: Date) -> [String: Any] {
        let moment = LumiLogic.moment(for: event, at: now)
        let entries: [[String: Any]] = (event.entries ?? []).map { entry in
            [
                "entry_id": entry.id.uuidString,
                "text": entry.text,
                "date": LumiLogic.dateKey(entry.date),
                "time": LumiLogic.hmString(entry.date),
                "photo_asset_id": entry.photoAssetID ?? "",
                "photo_file_name": entry.photoFileName ?? "",
                "has_photo": entry.photoAssetID != nil || entry.photoFileName != nil,
            ]
        }
        return [
            "event_id": event.id.uuidString,
            "title": event.title,
            "type": event.kind.rawValue,
            "date": LumiLogic.dateKey(event.date),
            "time": LumiLogic.hmString(event.date),
            "note": event.note,
            "category": event.resolvedCategory.rawValue,
            "color": event.color.rawValue,
            "custom_color_hex": event.customColorHex ?? "",
            "color_hex": event.colorHex,
            "entries": entries,
            "strong_reminder": event.strongReminder == true,
            "annual": event.annual == true,
            "is_annual_countdown": event.isAnnualCountdown,
            "is_sample": event.isSample,
            "template_id": event.templateID ?? "",
            "created_at": LumiLogic.cnDateTime(event.createdAt),
            "next_occurrence": LumiLogic.dateKey(moment.targetDate) + " " + LumiLogic.hmString(moment.targetDate),
        ]
    }

    private func aiTimerDictionary() -> [String: Any] {
        let timer = state.timer
        let now = Date()
        let total = timer.totalDuration > 0 ? timer.totalDuration : LumiLogic.duration(for: timer.mode, settings: state.settings)
        let remaining = LumiLogic.remaining(timer: timer, settings: state.settings, at: now)
        return [
            "mode": timer.mode.rawValue,
            "running": timer.running,
            "remaining_seconds": Int(max(0, remaining).rounded()),
            "total_seconds": Int(max(0, total).rounded()),
            "stored_remaining_seconds": timer.remaining,
            "stored_total_seconds": timer.totalDuration,
            "cycle_done": timer.cycleDone,
            "auto_next": state.settings.autoNext,
            "ends_at": timer.endsAt.map { LumiLogic.cnDateTime($0) } ?? "",
        ]
    }

    private func aiAppOverview() -> String {
        let now = Date()
        let entriesCount = state.events.reduce(0) { $0 + (($1.entries)?.count ?? 0) }
        let stats = state.stats
        let today = LumiLogic.dateKey(now)
        let todayStat = stats[today] ?? DayStat()
        let online = state.online
        let hotItems: [[String: Any]] = online.hot.map { item in
            ["title": item.title, "url": item.url, "hot": item.hot]
        }
        let onlinePayload: [String: Any] = [
            "quote": online.quote?.text ?? "",
            "quote_source": online.quote?.source ?? "",
            "quote_author": online.quote?.author ?? "",
            "quote_origin": online.quote?.origin ?? "",
            "quote_fetched_at": online.quote.map { LumiLogic.cnDateTime($0.fetchedAt) } ?? "",
            "hot_count": online.hot.count,
            "hot_items": hotItems,
            "hot_source": online.hotSource,
            "hot_fetched_at": online.hotFetchedAt.map { LumiLogic.cnDateTime($0) } ?? "",
            "clock_offset_seconds": online.clockOffset,
            "clock_synced_at": online.clockSyncedAt.map { LumiLogic.cnDateTime($0) } ?? "",
            "clock_source": online.clockSource ?? "",
            "clock_uncertainty_seconds": online.clockUncertainty ?? -1,
            "clock_round_trip_seconds": online.clockRoundTrip ?? -1,
        ]
        let widgetPayload: [String: Any] = [
            "single_default_event_id": state.widgetFeaturedEventID?.uuidString ?? "",
            "list_event_ids": (state.widgetEventIDs ?? []).map(\.uuidString),
            "shared_container_available": LumiWidgetStore.isSharedContainerAvailable,
            "widget_transport_ready": LumiWidgetStore.transportReady,
        ]
        let shifts: [String: Int] = [
            "quote": state.quoteShift,
            "romance": state.romanceShift,
            "encouragement": state.encourageShift,
        ]
        let payload: [String: Any] = [
            "now_local": LumiLogic.dateKey(now) + " " + LumiLogic.hmsString(now),
            "weekday": LumiLogic.weekday(now),
            "event_count": state.events.count,
            "diary_entry_count": entriesCount,
            "photo_note_count": (state.photoNotes ?? [:]).count,
            "todo_count": todos.count,
            "pending_todo_count": pendingTodoCount,
            "completed_todo_count": completedTodos.count,
            "grade_record_count": (state.gradeRecords ?? []).count,
            "sleep_record_count": (state.sleepRecords ?? []).count,
            "focus_stat_days": stats.count,
            "today_focus_sessions": todayStat.sessions,
            "today_focus_seconds": todayStat.focusSeconds,
            "featured_event_id": state.featuredEventID?.uuidString ?? "",
            "featured_title": featuredEvent?.title ?? "",
            "sticky_note": state.stickyNote ?? "",
            "copy_shifts": shifts,
            "timer": aiTimerDictionary(),
            "widgets": widgetPayload,
            "online": onlinePayload,
        ]
        return aiJSONResult(ok: true, message: "拾光当前概览。完整列表请继续调用对应读取工具。", payload: payload)
    }

    private func aiListEvents() -> String {
        let now = Date()
        let rows = state.events.map { aiEventDictionary($0, now: now) }
        return aiJSONResult(ok: true, message: "当前共有 \(rows.count) 个日子。", payload: ["events": rows])
    }

    private func aiGetEvent(_ args: [String: Any]) -> String {
        guard let match = aiResolveEvent(args) else {
            return aiJSONResult(ok: false, message: "没有找到这个日子。请先用 list_events 取得准确的 event_id。")
        }
        return aiJSONResult(ok: true, message: "已读取「\(match.event.title)」的完整数据。", payload: ["event": aiEventDictionary(match.event, now: Date())])
    }

    private func aiGetSettings() -> String {
        let settings = state.settings
        let payload: [String: Any] = [
            "focus_minutes": settings.focusMinutes,
            "short_minutes": settings.shortMinutes,
            "long_minutes": settings.longMinutes,
            "cycles": settings.cycles,
            "auto_next": settings.autoNext,
            "sound": settings.sound,
            "notifications": settings.notifications,
            "haptics": settings.haptics,
            "appearance": settings.appearance.rawValue,
            "accent_hex": settings.accentHex ?? "",
            "accent_is_default": settings.accentHex == nil,
            "accent_hex_is_explicit": settings.accentHex != nil,
            "font_choice": (settings.fontChoice ?? .system).rawValue,
            "font_choice_is_explicit": settings.fontChoice != nil,
            "chime_style": (settings.chimeStyle ?? .soft).rawValue,
            "chime_style_is_explicit": settings.chimeStyle != nil,
            "hot_feed": (settings.hotFeed ?? .weibo).rawValue,
            "hot_enabled": settings.hotEnabled,
            "language": (settings.language ?? .zhHans).rawValue,
            "language_is_explicit": settings.language != nil,
            "featured_event_id": state.featuredEventID?.uuidString ?? "",
            "sticky_note_is_set": state.stickyNote != nil,
            "widget_single_default_event_id": state.widgetFeaturedEventID?.uuidString ?? "",
            "widget_list_event_ids": (state.widgetEventIDs ?? []).map(\.uuidString),
            "widget_shared_container_available": LumiWidgetStore.isSharedContainerAvailable,
            "widget_transport_ready": LumiWidgetStore.transportReady,
            "passcode_enabled": passcodeEnabled,
            "face_id_enabled": faceIDEnabled,
            "security_note": "锁屏密码、面容 ID 和 DeepSeek API Key 不对小光开放，也不能通过小光修改；它们只能在设置里手动调整。",
        ]
        return aiJSONResult(ok: true, message: "已读取拾光设置。", payload: payload)
    }

    private func aiListFocusHistory() -> String {
        let rows: [[String: Any]] = state.stats.keys.sorted().map { key in
            let stat = state.stats[key] ?? DayStat()
            return [
                "date": key,
                "sessions": stat.sessions,
                "focus_seconds": stat.focusSeconds,
                "focus_minutes": Double(stat.focusSeconds) / 60.0,
            ]
        }
        return aiJSONResult(ok: true, message: "共有 \(rows.count) 天专注记录。", payload: [
            "records": rows,
            "today": LumiLogic.dateKey(Date()),
        ])
    }

    private func aiGetTimer() -> String {
        return aiJSONResult(ok: true, message: "当前计时器状态。", payload: aiTimerDictionary())
    }

    private func aiListPhotoNotes() -> String {
        let rows: [[String: Any]] = (state.photoNotes ?? [:]).sorted { $0.value.updatedAt > $1.value.updatedAt }.map { key, note in
            [
                "asset_id": key,
                "note": note.text,
                "updated_at": LumiLogic.cnDateTime(note.updatedAt),
            ]
        }
        return aiJSONResult(ok: true, message: "共有 \(rows.count) 条照片私有备注。", payload: ["notes": rows])
    }

    private func aiTodoDictionary(_ todo: LumiTodo) -> [String: Any] {
        let now = Date()
        let overdue = todo.dueDate.map { !todo.isCompleted && TodoDateText.isOverdue($0, now: now) } ?? false
        return [
            "todo_id": todo.id.uuidString,
            "title": todo.title,
            "note": todo.note,
            "due_date": todo.dueDate.map { LumiLogic.dateKey($0) } ?? "",
            "due_time": todo.dueDate.map { LumiLogic.hmString($0) } ?? "",
            "completed": todo.isCompleted,
            "completed_at": todo.completedAt.map { LumiLogic.cnDateTime($0) } ?? "",
            "important": todo.priority > 0,
            "priority": todo.priority,
            "overdue": overdue,
            "created_at": LumiLogic.cnDateTime(todo.createdAt),
        ]
    }

    private func aiListTodos() -> String {
        let rows = pendingTodos.map(aiTodoDictionary) + completedTodos.map(aiTodoDictionary)
        return aiJSONResult(ok: true, message: "共有 \(rows.count) 件待办，其中 \(pendingTodoCount) 件待完成。", payload: [
            "todos": rows,
            "pending_count": pendingTodoCount,
            "completed_count": completedTodos.count,
        ])
    }

    // MARK: - Sleep record read tool

    private func aiSleepRecordDictionary(_ record: LumiSleepRecord) -> [String: Any] {
        let day = LumiLogic.dateKey(record.wakeTime)
        return [
            "date": day,
            "bedtime": LumiLogic.cnDateTime(record.bedtime),
            "wake_time": LumiLogic.cnDateTime(record.wakeTime),
            "duration_minutes": record.durationMinutes,
            "quality": record.quality,
            "has_stages": record.hasStages,
            "deep_minutes": record.deepMinutes ?? 0,
            "light_minutes": record.lightMinutes ?? 0,
            "rem_minutes": record.remMinutes ?? 0,
            "awake_minutes": record.awakeMinutes ?? 0,
            "wake_count": record.wakeCount ?? 0,
            "awake_periods": record.awakePeriods ?? "",
            "has_score": record.sleepScore != nil,
            "score": record.sleepScore ?? 0,
            "note": record.note,
        ]
    }

    private func aiListSleepRecords() -> String {
        let rows = (state.sleepRecords ?? []).sorted { $0.wakeTime < $1.wakeTime }
        let averageMinutes = rows.isEmpty ? 0 : rows.map(\.durationMinutes).reduce(0, +) / rows.count
        return aiJSONResult(ok: true, message: "当前共有 \(rows.count) 条睡眠记录。只有填写过深睡、浅睡或快速眼动等阶段，才会有分项数据和参考评分（has_score=true）；没有填写时这些值为 0 且 has_score=false。评分不是医疗测量。", payload: [
            "records": rows.map(aiSleepRecordDictionary),
            "count": rows.count,
            "average_duration_minutes": averageMinutes,
            "today": LumiLogic.dateKey(Date()),
        ])
    }

    private func aiSleepDateTime(_ raw: String) -> Date? {
        let parts = raw.split(separator: "T", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return nil }
        return aiParseDate(String(parts[0]), time: String(parts[1]))
    }

    private func aiCreateSleepRecord(_ args: [String: Any]) -> String {
        let dateText = aiTrimmed(args["date"]) ?? LumiLogic.dateKey(Date())
        var bedtime: Date?
        var wakeTime: Date?
        if let raw = aiTrimmed(args["bedtime"]) { bedtime = aiSleepDateTime(raw) }
        if let raw = aiTrimmed(args["wake_time"]) { wakeTime = aiSleepDateTime(raw) }
        if bedtime == nil || wakeTime == nil {
            if args["bedtime"] != nil || args["wake_time"] != nil {
                return aiJSONResult(ok: false, message: "bedtime 或 wake_time 的格式不对，请使用本地 YYYY-MM-DDTHH:MM。")
            }
            guard let rawTotal = args["total_minutes"], !(rawTotal is NSNull),
                  let total = aiDoubleValue(rawTotal), total.isFinite, total >= 1, total <= 1440 else {
                return aiJSONResult(ok: false, message: "需要 date+total_minutes（总分钟数 1–1440），或 bedtime 和 wake_time。")
            }
            guard let wake = aiParseDate(dateText, time: "07:00") else {
                return aiJSONResult(ok: false, message: "date 格式不对，请使用 YYYY-MM-DD。")
            }
            wakeTime = wake
            bedtime = wake.addingTimeInterval(-total * 60)
        }
        guard let bed = bedtime, let wake = wakeTime else {
            return aiJSONResult(ok: false, message: "需要 date+total_minutes，或 bedtime 和 wake_time。")
        }
        guard wake > bed else { return aiJSONResult(ok: false, message: "起床时间需要晚于入睡时间。") }
        let total = Int((wake.timeIntervalSince(bed) / 60).rounded())
        guard total >= 1, total <= 1440 else { return aiJSONResult(ok: false, message: "单次睡眠需在 1 分钟到 24 小时之间。") }
        var stages: [String: Int] = [:]
        for key in ["deep_minutes", "light_minutes", "rem_minutes", "awake_minutes"] {
            guard args[key] != nil else { continue }
            if args[key] is NSNull { continue }
            guard let number = aiDoubleValue(args[key]), number.isFinite, number >= 0, number <= 1440 else {
                return aiJSONResult(ok: false, message: "睡眠阶段分钟数必须在 0 到 1440 之间。")
            }
            stages[key] = Int(number.rounded())
        }
        let stageTotal = stages.values.reduce(0, +)
        guard stageTotal <= total else {
            return aiJSONResult(ok: false, message: "睡眠阶段时长总和不能超过总睡眠时长。")
        }
        var wakeCount = 0
        if let raw = args["wake_count"], !(raw is NSNull) {
            guard let number = aiDoubleValue(raw), number.isFinite, number >= 0, number <= 99 else {
                return aiJSONResult(ok: false, message: "半夜醒了几次需要填 0 到 99 之间的整数。")
            }
            wakeCount = Int(number.rounded())
        }
        let periods = aiTrimmed(args["awake_periods"]) ?? ""
        guard periods.count <= 120 else { return aiJSONResult(ok: false, message: "醒着的时间段最多写 120 个字。") }
        let qualityValue = aiDoubleValue(args["quality"]) ?? 3
        guard qualityValue >= 1, qualityValue <= 5 else { return aiJSONResult(ok: false, message: "睡眠质量需要 1 到 5 星。") }
        let quality = Int(qualityValue.rounded())
        let note = aiTrimmed(args["note"]) ?? ""
        guard note.count <= 500 else { return aiJSONResult(ok: false, message: "备注最多 500 个字。") }
        var record = LumiSleepRecord()
        record.bedtime = bed
        record.wakeTime = wake
        record.quality = quality
        record.note = note
        if stageTotal > 0 {
            record.deepMinutes = stages["deep_minutes"] ?? 0
            record.lightMinutes = stages["light_minutes"] ?? 0
            record.remMinutes = stages["rem_minutes"] ?? 0
            record.awakeMinutes = stages["awake_minutes"] ?? 0
        }
        record.wakeCount = wakeCount > 0 ? wakeCount : nil
        record.awakePeriods = periods.isEmpty ? nil : periods
        addSleepRecord(record)
        showToast("已记下这一晚的睡眠。", symbol: "moon.stars.fill")
        return aiJSONResult(ok: true, message: "已新增睡眠记录。", payload: ["sleep_record": aiSleepRecordDictionary(record)])
    }

    // MARK: - Grade record tools

    func aiGradeNumberText(_ value: Double) -> String {
        if value.rounded() == value { return String(Int(value)) }
        return String(format: "%.2f", value)
    }

    private func aiGradeRecordDictionary(_ record: LumiGradeRecord) -> [String: Any] {
        [
            "record_id": record.id.uuidString,
            "date": LumiLogic.dateKey(record.date),
            "subject": record.subject,
            "title": record.title,
            "score": record.score,
            "full_score": record.fullScore,
            "percentage": record.percentage,
            "note": record.note,
        ]
    }

    func aiResolveGradeRecord(_ args: [String: Any]) -> (index: Int, record: LumiGradeRecord)? {
        guard let raw = aiTrimmed(args["record_id"]), let id = UUID(uuidString: raw),
              let list = state.gradeRecords,
              let index = list.firstIndex(where: { $0.id == id }) else { return nil }
        return (index, list[index])
    }

    private func aiListGradeRecords() -> String {
        let rows = (state.gradeRecords ?? []).sorted { $0.date < $1.date }
        let average = rows.isEmpty ? 0 : rows.map(\.percentage).reduce(0, +) / Double(rows.count)
        return aiJSONResult(ok: true, message: "当前共有 \(rows.count) 条成绩记录。", payload: [
            "records": rows.map(aiGradeRecordDictionary),
            "count": rows.count,
            "average_percentage": average,
            "today": LumiLogic.dateKey(Date()),
        ])
    }

    private func aiCreateGradeRecord(_ args: [String: Any]) -> String {
        let subject = aiTrimmed(args["subject"]) ?? ""
        guard !subject.isEmpty else { return aiJSONResult(ok: false, message: "缺少科目 subject。") }
        guard subject.count <= 60 else { return aiJSONResult(ok: false, message: "科目最多 60 个字符。") }
        guard let score = aiDoubleValue(args["score"]), score.isFinite else {
            return aiJSONResult(ok: false, message: "缺少有效数字 score（得分）。")
        }
        let fullScore: Double
        if let rawFull = args["full_score"], !(rawFull is NSNull) {
            guard let parsedFull = aiDoubleValue(rawFull), parsedFull.isFinite else {
                return aiJSONResult(ok: false, message: "full_score（满分）必须是数字。")
            }
            fullScore = parsedFull
        } else {
            fullScore = 100
        }
        guard fullScore > 0 else { return aiJSONResult(ok: false, message: "满分需要大于 0。") }
        guard score >= 0, score <= fullScore else {
            return aiJSONResult(ok: false, message: "得分需要在 0 到满分之间。")
        }
        let dateString = aiTrimmed(args["date"]) ?? LumiLogic.dateKey(Date())
        guard !dateString.isEmpty, let date = aiParseDate(dateString, time: "00:00") else {
            return aiJSONResult(ok: false, message: "日期格式不对，请使用 YYYY-MM-DD。")
        }
        let title = aiTrimmed(args["title"]) ?? ""
        guard title.count <= 80 else { return aiJSONResult(ok: false, message: "考试或作业名称最多 80 个字符。") }
        let note = aiTrimmed(args["note"]) ?? ""
        guard note.count <= 500 else { return aiJSONResult(ok: false, message: "备注最多 500 个字符。") }
        let record = LumiGradeRecord(date: date, subject: subject, title: title, score: score, fullScore: fullScore, note: note)
        addGradeRecord(record)
        showToast("已记下成绩：\(subject) \(aiGradeNumberText(score))/\(aiGradeNumberText(fullScore))。", symbol: "chart.line.uptrend.xyaxis")
        return aiJSONResult(ok: true, message: "已新增一条成绩记录。", payload: ["grade_record": aiGradeRecordDictionary(record)])
    }

    private func aiUpdateGradeRecord(_ args: [String: Any]) -> String {
        guard let match = aiResolveGradeRecord(args) else {
            return aiJSONResult(ok: false, message: "没有找到这条成绩记录。请先调用 list_grade_records 取得准确的 record_id。")
        }
        var updated = match.record
        var changed: [String] = []
        if let raw = args["subject"] as? String {
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return aiJSONResult(ok: false, message: "科目不能为空。") }
            guard clean.count <= 60 else { return aiJSONResult(ok: false, message: "科目最多 60 个字符。") }
            if clean != updated.subject { updated.subject = clean; changed.append("科目") }
        }
        if let raw = args["title"] as? String {
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard clean.count <= 80 else { return aiJSONResult(ok: false, message: "考试或作业名称最多 80 个字符。") }
            if clean != updated.title { updated.title = clean; changed.append("名称") }
        }
        if args["score"] != nil, !(args["score"] is NSNull) {
            guard let value = aiDoubleValue(args["score"]), value.isFinite else {
                return aiJSONResult(ok: false, message: "score（得分）必须是数字。")
            }
            if value != updated.score { updated.score = value; changed.append("得分") }
        }
        if args["full_score"] != nil, !(args["full_score"] is NSNull) {
            guard let value = aiDoubleValue(args["full_score"]), value.isFinite else {
                return aiJSONResult(ok: false, message: "full_score（满分）必须是数字。")
            }
            if value != updated.fullScore { updated.fullScore = value; changed.append("满分") }
        }
        if let raw = args["date"] as? String {
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty, let parsed = aiParseDate(clean, time: "00:00") else {
                return aiJSONResult(ok: false, message: "日期格式不对，请使用 YYYY-MM-DD。")
            }
            if parsed != updated.date { updated.date = parsed; changed.append("日期") }
        }
        if let raw = args["note"] as? String {
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard clean.count <= 500 else { return aiJSONResult(ok: false, message: "备注最多 500 个字符。") }
            if clean != updated.note { updated.note = clean; changed.append("备注") }
        }
        guard updated.fullScore > 0 else { return aiJSONResult(ok: false, message: "满分需要大于 0。") }
        guard updated.score >= 0, updated.score <= updated.fullScore else {
            return aiJSONResult(ok: false, message: "得分需要在 0 到满分之间。")
        }
        guard updated != match.record else { return aiJSONResult(ok: true, message: "这条成绩记录没有变化。") }
        updateGradeRecord(updated)
        showToast("成绩记录已更新。", symbol: "chart.line.uptrend.xyaxis")
        return aiJSONResult(ok: true, message: "已更新成绩记录。", payload: [
            "grade_record": aiGradeRecordDictionary(updated),
            "changed": changed,
        ])
    }

    private func aiDeleteGradeRecord(_ args: [String: Any]) -> String {
        guard let match = aiResolveGradeRecord(args) else {
            return aiJSONResult(ok: false, message: "没有找到这条成绩记录。请先调用 list_grade_records 取得准确的 record_id。")
        }
        deleteGradeRecord(match.record.id)
        showToast("这条成绩记录已删除。", symbol: "chart.line.uptrend.xyaxis")
        return aiJSONResult(ok: true, message: "已删除成绩记录。", payload: ["record_id": match.record.id.uuidString])
    }

    private func aiCalculateDays(_ args: [String: Any]) -> String {
        guard let from = aiParseDayOnly(args["from_date"] as? String ?? ""),
              let to = aiParseDayOnly(args["to_date"] as? String ?? "") else {
            return aiJSONResult(ok: false, message: "日期格式不对，请使用 YYYY-MM-DD。")
        }
        let calendar = LumiLogic.calendar
        let days = calendar.dateComponents([.day], from: from, to: to).day ?? 0
        let inclusive = abs(days) + 1
        let direction = days > 0 ? "晚" : (days < 0 ? "早" : "同一天")
        return aiJSONResult(
            ok: true,
            message: "从 \(LumiLogic.dateKey(from)) 到 \(LumiLogic.dateKey(to))：相隔 \(abs(days)) 天（后者比前者\(direction)）；如果首尾都算，共 \(inclusive) 天。",
            payload: ["days": days, "inclusive_days": inclusive]
        )
    }

    // MARK: - Event writes

    private func aiCreateEvent(_ args: [String: Any]) -> String {
        let title = (aiTrimmed(args["title"]) ?? "")
        guard !title.isEmpty else { return aiJSONResult(ok: false, message: "缺少日子名称 title。") }
        guard title.count <= 60 else { return aiJSONResult(ok: false, message: "日子名称最多 60 个字符，请简短一些。") }
        guard let typeRaw = args["type"] as? String, let type = EventKind(rawValue: typeRaw) else {
            return aiJSONResult(ok: false, message: "type 必须是 countdown 或 anniversary。")
        }
        let dateString = args["date"] as? String ?? ""
        let timeString = args["time"] as? String ?? "00:00"
        guard let date = aiParseDate(dateString, time: timeString) else {
            return aiJSONResult(ok: false, message: "日期格式不对，请使用 YYYY-MM-DD 和 HH:MM。")
        }
        var color = LumiColor.rose
        if let colorRaw = args["color"] as? String {
            guard let picked = LumiColor(rawValue: colorRaw) else {
                return aiJSONResult(ok: false, message: "未知的颜色预设：\(colorRaw)。可选：rose, peach, sage, ocean, violet, gold, mint, sky, lemon, sakura, lavender, coral。")
            }
            color = picked
        }
        var customHex: String?
        if let rawHex = aiTrimmed(args["custom_color_hex"]), !rawHex.isEmpty {
            guard let hex = aiNormalizeHex(rawHex) else {
                return aiJSONResult(ok: false, message: "custom_color_hex 必须是 #RRGGBB 格式。")
            }
            customHex = hex
        }
        var category = (type == .anniversary ? LumiEventCategory.anniversary : .life)
        if let categoryRaw = args["category"] as? String {
            guard let picked = LumiEventCategory(rawValue: categoryRaw) else {
                return aiJSONResult(ok: false, message: "未知的分类：\(categoryRaw)。")
            }
            category = picked
        }
        var event = DayEvent(title: title, kind: type, date: date, color: color)
        let note = (args["note"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard note.count <= 180 else {
            return aiJSONResult(ok: false, message: "备注最多 180 个字符；请缩短后再试，不会悄悄截断。")
        }
        event.note = note
        event.category = category
        event.strongReminder = args["strong_reminder"] as? Bool ?? false
        // Annual repeat is a countdown-only concept; never store a misleading
        // annual=true on an anniversary.
        event.annual = type == .countdown ? (args["annual"] as? Bool ?? false) : false
        event.customColorHex = customHex
        saveEvent(event, isNew: true)
        guard let created = state.events.last else {
            return aiJSONResult(ok: false, message: "没有保存成功，请再试一次。")
        }
        return aiJSONResult(
            ok: true,
            message: "已创建「\(created.title)」，日期 \(LumiLogic.cnDate(created.date)) \(LumiLogic.hmString(created.date))，ID \(created.id.uuidString)。",
            payload: ["event_id": created.id.uuidString]
        )
    }

    private func aiUpdateEvent(_ args: [String: Any]) -> String {
        switch aiEventUpdateOutcome(args) {
        case .failure(let message):
            return aiJSONResult(ok: false, message: message)
        case .success(let event, let changes):
            guard !changes.isEmpty else {
                return aiJSONResult(ok: true, message: "没有需要修改的内容，数据保持不变。")
            }
            saveEvent(event, isNew: false)
            return aiJSONResult(
                ok: true,
                message: "已更新「\(event.title)」：\(LumiLogic.cnDateTime(event.date))。",
                payload: ["event_id": event.id.uuidString]
            )
        }
    }

    private func aiEventUpdateOutcome(_ args: [String: Any]) -> AIEventUpdateOutcome {
        guard let match = aiResolveEvent(args) else {
            return .failure("没有找到要修改的日子。请先用 list_events 取得准确的 event_id。")
        }
        var event = match.event
        var changes: [String] = []
        var touched = false

        if let raw = args["title"] as? String {
            touched = true
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return .failure("日子名称不能为空。") }
            guard trimmed.count <= 60 else { return .failure("日子名称最多 60 个字符。") }
            if event.title != trimmed {
                changes.append("名称")
                event.title = trimmed
            }
        }
        if let raw = args["type"] as? String {
            touched = true
            guard let type = EventKind(rawValue: raw) else { return .failure("type 必须是 countdown 或 anniversary。") }
            if event.kind != type {
                changes.append("类型")
                event.kind = type
            }
        }
        if args["date"] is String || args["time"] is String {
            touched = true
            let datePart = (args["date"] as? String) ?? LumiLogic.dateKey(event.date)
            let timePart = (args["time"] as? String) ?? LumiLogic.hmString(event.date)
            guard let date = aiParseDate(datePart, time: timePart) else {
                return .failure("日期格式不对，请使用 YYYY-MM-DD 和 HH:MM。")
            }
            if event.date != date {
                changes.append("日期时间")
                event.date = date
            }
        }
        if let raw = args["note"] as? String {
            touched = true
            let note = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard note.count <= 180 else {
                return .failure("备注最多 180 个字符；请缩短后再试，不会悄悄截断。")
            }
            if event.note != note {
                changes.append("备注")
                event.note = note
            }
        }
        if let raw = args["category"] as? String {
            touched = true
            guard let category = LumiEventCategory(rawValue: raw) else { return .failure("未知的分类：\(raw)。") }
            if event.resolvedCategory != category {
                changes.append("分类")
                event.category = category
            }
        }
        if let raw = args["color"] as? String {
            touched = true
            guard let color = LumiColor(rawValue: raw) else { return .failure("未知的颜色预设：\(raw)。") }
            if event.color != color {
                changes.append("颜色")
                event.color = color
            }
            if args["custom_color_hex"] == nil, event.customColorHex != nil {
                changes.append("自定义颜色")
                event.customColorHex = nil
            }
        }
        if let raw = args["custom_color_hex"] as? String {
            touched = true
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                if event.customColorHex != nil {
                    changes.append("自定义颜色")
                    event.customColorHex = nil
                }
            } else {
                guard let hex = aiNormalizeHex(trimmed) else {
                    return .failure("custom_color_hex 必须是 #RRGGBB 格式。")
                }
                if event.customColorHex != hex {
                    changes.append("自定义颜色")
                    event.customColorHex = hex
                }
            }
        }
        if let value = args["strong_reminder"] as? Bool {
            touched = true
            if (event.strongReminder ?? false) != value {
                changes.append("强提醒")
                event.strongReminder = value
            }
        }
        if let value = args["annual"] as? Bool {
            touched = true
            guard !(value && event.kind == .anniversary) else {
                return .failure("只有倒数日可以每年重复；纪念日不需要这个开关。")
            }
            if (event.annual ?? false) != value {
                changes.append("每年重复")
                event.annual = value
            }
        }
        if event.kind == .anniversary, event.annual == true {
            event.annual = false
            if !changes.contains("每年重复") { changes.append("每年重复") }
        }
        guard touched else { return .failure("没有提供要修改的字段。") }
        return .success(event, changes)
    }

    private func aiDeleteEvent(_ args: [String: Any]) -> String {
        guard let event = aiResolveEvent(args)?.event else {
            return aiJSONResult(ok: false, message: "没有找到要删除的日子。请先用 list_events 取得准确的 event_id。")
        }
        let title = event.title
        let entryCount = event.entries?.count ?? 0
        deleteEvent(event.id)
        return aiJSONResult(ok: true, message: "已删除日子「\(title)」及其 \(entryCount) 条日记。")
    }

    private func aiSetFeatured(_ args: [String: Any]) -> String {
        let raw = (args["event_id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty {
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
        let text = (args["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count <= 160 else {
            return aiJSONResult(ok: false, message: "今日纸条最多 160 个字符；请缩短后再试，不会悄悄截断。")
        }
        setTodayDailyNotes(text)
        showToast(text.isEmpty ? "已清空今日纸条。" : "今日纸条已更新。", symbol: "note.text")
        return aiJSONResult(ok: true, message: text.isEmpty ? "已清空今日纸条。" : "今日纸条已更新。")
    }

    // MARK: - Diary entries

    private func aiAddDiaryEntry(_ args: [String: Any]) -> String {
        guard let match = aiResolveEvent(args) else {
            return aiJSONResult(ok: false, message: "没有找到要添加日记的日子。请先用 list_events 取得准确的 event_id。")
        }
        let text = (args["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let photoAssetID = (args["photo_asset_id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !photoAssetID.isEmpty else {
            return aiJSONResult(ok: false, message: "这条日记既没有文字也没有照片，请提供 text 或 photo_asset_id。")
        }
        if !photoAssetID.isEmpty, !LumiPhotoLibrary.assetExists(photoAssetID) {
            return aiJSONResult(ok: false, message: "在系统相册里找不到这个 photo_asset_id。请先用 list_events 核对已有照片引用，不要编造相册 ID。")
        }
        let now = Date()
        let datePart = args["date"] as? String ?? LumiLogic.dateKey(now)
        let timePart = args["time"] as? String ?? LumiLogic.hmString(now)
        guard let date = aiParseDate(datePart, time: timePart) else {
            return aiJSONResult(ok: false, message: "日期格式不对，请使用 YYYY-MM-DD 和 HH:MM。")
        }
        var event = match.event
        var entries = event.entries ?? []
        let entry = DiaryEntry(text: text, date: date, photoAssetID: photoAssetID.isEmpty ? nil : photoAssetID)
        entries.append(entry)
        event.entries = entries
        saveEvent(event, isNew: false)
        return aiJSONResult(
            ok: true,
            message: "已在「\(event.title)」添加一条日记。",
            payload: ["event_id": event.id.uuidString, "entry_id": entry.id.uuidString]
        )
    }

    private func aiUpdateDiaryEntry(_ args: [String: Any]) -> String {
        guard let match = aiResolveEvent(args) else {
            return aiJSONResult(ok: false, message: "没有找到对应的日子。请先用 list_events 取得准确的 event_id。")
        }
        guard let rawEntryID = args["entry_id"] as? String,
              let entryID = UUID(uuidString: rawEntryID.trimmingCharacters(in: .whitespacesAndNewlines)),
              let entryIndex = match.event.entries?.firstIndex(where: { $0.id == entryID }) else {
            return aiJSONResult(ok: false, message: "没有找到这条日记。请先用 list_events 取得准确的 entry_id。")
        }
        var event = match.event
        var entries = event.entries ?? []
        let original = entries[entryIndex]
        var entry = original
        var touched = false
        var changeCount = 0

        if let raw = args["text"] as? String {
            touched = true
            let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if entry.text != text {
                entry.text = text
                changeCount += 1
            }
        }
        if args["date"] is String || args["time"] is String {
            touched = true
            let datePart = (args["date"] as? String) ?? LumiLogic.dateKey(entry.date)
            let timePart = (args["time"] as? String) ?? LumiLogic.hmString(entry.date)
            guard let date = aiParseDate(datePart, time: timePart) else {
                return aiJSONResult(ok: false, message: "日期格式不对，请使用 YYYY-MM-DD 和 HH:MM。")
            }
            if entry.date != date {
                entry.date = date
                changeCount += 1
            }
        }
        var wantsRemovePhoto = false
        if let remove = args["remove_photo"] as? Bool, remove {
            touched = true
            wantsRemovePhoto = true
            if entry.photoAssetID != nil || entry.photoFileName != nil {
                changeCount += 1
            }
            entry.photoAssetID = nil
            entry.photoFileName = nil
        }
        if let raw = args["photo_asset_id"] as? String {
            touched = true
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                if entry.photoAssetID != nil || entry.photoFileName != nil { changeCount += 1 }
                entry.photoAssetID = nil
                if !wantsRemovePhoto { entry.photoFileName = nil }
            } else if wantsRemovePhoto {
                return aiJSONResult(ok: false, message: "不要同时提供 remove_photo=true 和 photo_asset_id。")
            } else {
                guard LumiPhotoLibrary.assetExists(trimmed) else {
                    return aiJSONResult(ok: false, message: "在系统相册里找不到这个 photo_asset_id。请使用已有的相册照片引用，不要编造 ID。")
                }
                if entry.photoAssetID != trimmed || entry.photoFileName != nil { changeCount += 1 }
                entry.photoAssetID = trimmed
                entry.photoFileName = nil
            }
        }
        guard touched else {
            return aiJSONResult(ok: false, message: "没有提供要修改的日记字段。")
        }
        guard !entry.text.isEmpty || entry.photoAssetID != nil || entry.photoFileName != nil else {
            return aiJSONResult(ok: false, message: "一条日记不能同时没有文字和照片；如果要全部删除，请使用 delete_diary_entry。")
        }
        guard changeCount > 0 else {
            return aiJSONResult(ok: true, message: "没有需要修改的内容，数据保持不变。")
        }
        let oldFile = original.photoFileName
        entries[entryIndex] = entry
        event.entries = entries
        guard saveEvent(event, isNew: false) else {
            return aiJSONResult(ok: false, message: "修改没有写入本机，请检查存储空间后重试。")
        }
        if let oldFile, oldFile != entry.photoFileName {
            LumiPhotoStore.remove(named: oldFile)
        }
        return aiJSONResult(
            ok: true,
            message: "已更新「\(event.title)」的一条日记。",
            payload: ["event_id": event.id.uuidString, "entry_id": entry.id.uuidString]
        )
    }

    private func aiDeleteDiaryEntry(_ args: [String: Any]) -> String {
        guard let match = aiResolveEvent(args) else {
            return aiJSONResult(ok: false, message: "没有找到对应的日子。请先用 list_events 取得准确的 event_id。")
        }
        guard let rawID = args["entry_id"] as? String,
              let entryID = UUID(uuidString: rawID.trimmingCharacters(in: .whitespacesAndNewlines)),
              var entries = match.event.entries,
              let index = entries.firstIndex(where: { $0.id == entryID }) else {
            return aiJSONResult(ok: false, message: "没有找到这条日记。请先用 list_events 取得准确的 entry_id。")
        }
        let removed = entries.remove(at: index)
        var event = match.event
        event.entries = entries.isEmpty ? nil : entries
        guard saveEvent(event, isNew: false) else {
            return aiJSONResult(ok: false, message: "删除没有写入本机，这条日记仍然保留。")
        }
        if let fileName = removed.photoFileName { LumiPhotoStore.remove(named: fileName) }
        return aiJSONResult(ok: true, message: "已从「\(event.title)」删除一条日记。")
    }

    // MARK: - Photo notes

    private func aiSetPhotoNote(_ args: [String: Any]) -> String {
        let assetID = (args["asset_id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let text = (args["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !assetID.isEmpty else { return aiJSONResult(ok: false, message: "缺少 asset_id。") }
        guard !text.isEmpty else { return aiJSONResult(ok: false, message: "备注不能为空；要删除备注请调用 delete_photo_note。") }
        guard LumiPhotoLibrary.assetExists(assetID) else {
            return aiJSONResult(ok: false, message: "在系统相册里找不到这个 asset_id，不能给不存在的照片写备注。")
        }
        guard text.count <= 1000 else {
            return aiJSONResult(ok: false, message: "照片备注最多 1000 个字符；请缩短后再试，不会悄悄截断。")
        }
        setPhotoNote(assetID: assetID, text: text)
        return aiJSONResult(ok: true, message: "已保存这张照片的私有备注。", payload: ["asset_id": assetID])
    }

    private func aiDeletePhotoNote(_ args: [String: Any]) -> String {
        let assetID = (args["asset_id"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !assetID.isEmpty else { return aiJSONResult(ok: false, message: "缺少 asset_id。") }
        guard state.photoNotes?[assetID] != nil else {
            return aiJSONResult(ok: true, message: "这张照片本来没有备注。")
        }
        setPhotoNote(assetID: assetID, text: "")
        return aiJSONResult(ok: true, message: "已删除这张照片的私有备注。", payload: ["asset_id": assetID])
    }

    // MARK: - To-do writes

    /// Resolve only an unambiguous to-do. If someone has two items with the
    /// same title, the model is told to read the list and use `todo_id`
    /// instead of guessing which one to change.
    func aiResolveTodo(_ args: [String: Any]) -> (index: Int, todo: LumiTodo)? {
        let list = todos
        if let raw = aiTrimmed(args["todo_id"]), let id = UUID(uuidString: raw),
           let index = list.firstIndex(where: { $0.id == id }) {
            return (index, list[index])
        }
        if let title = aiTrimmed(args["or_title"]), !title.isEmpty {
            let matches = list.indices.filter { list[$0].title.localizedCaseInsensitiveCompare(title) == .orderedSame }
            if matches.count == 1 { return (matches[0], list[matches[0]]) }
        }
        return nil
    }

    private func aiCreateTodo(_ args: [String: Any]) -> String {
        let title = aiTrimmed(args["title"]) ?? ""
        guard !title.isEmpty else { return aiJSONResult(ok: false, message: "缺少待办标题 title。") }
        guard title.count <= 80 else { return aiJSONResult(ok: false, message: "待办标题最多 80 个字符。") }
        var due: Date?
        if let day = aiTrimmed(args["due_date"]) {
            guard !day.isEmpty else { return aiJSONResult(ok: false, message: "due_date 不能为空字符串；不设日期请省略这个参数。") }
            guard let parsed = aiParseDate(day, time: aiTrimmed(args["due_time"]) ?? "09:00") else {
                return aiJSONResult(ok: false, message: "截止日期格式不对，请使用 YYYY-MM-DD 和 HH:MM。")
            }
            due = parsed
        } else if args["due_time"] != nil {
            return aiJSONResult(ok: false, message: "设置 due_time 时也要提供 due_date。")
        }
        let important = (args["important"] as? Bool) ?? false
        let note = aiTrimmed(args["note"]) ?? ""
        guard note.count <= 500 else {
            return aiJSONResult(ok: false, message: "待办说明最多 500 个字符；请缩短后再试，不会悄悄截断。")
        }
        guard let created = addTodo(title: title, note: note, dueDate: due, priority: important ? 1 : 0) else {
            return aiJSONResult(ok: false, message: "待办没有保存成功，请再试一次。")
        }
        showToast("已加入待办「\(created.title)」。", symbol: "checklist")
        return aiJSONResult(ok: true, message: "已新增待办「\(created.title)」。", payload: ["todo": aiTodoDictionary(created)])
    }

    private func aiUpdateTodo(_ args: [String: Any]) -> String {
        guard let match = aiResolveTodo(args) else {
            return aiJSONResult(ok: false, message: "没有找到唯一匹配的待办。请先调用 list_todos 取得准确的 todo_id。")
        }
        var updated = match.todo
        var changed: [String] = []
        if let raw = args["title"] as? String {
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return aiJSONResult(ok: false, message: "待办标题不能为空。") }
            guard clean.count <= 80 else { return aiJSONResult(ok: false, message: "待办标题最多 80 个字符；请缩短后再试。") }
            if clean != updated.title { updated.title = clean; changed.append("标题") }
        }
        if let raw = args["note"] as? String {
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard clean.count <= 500 else { return aiJSONResult(ok: false, message: "待办说明最多 500 个字符；请缩短后再试，不会悄悄截断。") }
            if clean != updated.note { updated.note = clean; changed.append("备注") }
        }
        if (args["clear_due"] as? Bool) == true {
            if updated.dueDate != nil { updated.dueDate = nil; changed.append("截止日期") }
        } else if let rawDate = aiTrimmed(args["due_date"]) {
            let time = aiTrimmed(args["due_time"]) ?? updated.dueDate.map { LumiLogic.hmString($0) } ?? "09:00"
            guard !rawDate.isEmpty, let parsed = aiParseDate(rawDate, time: time) else {
                return aiJSONResult(ok: false, message: "截止日期格式不对，请使用 YYYY-MM-DD 和 HH:MM；清除日期请用 clear_due=true。")
            }
            if parsed != updated.dueDate { updated.dueDate = parsed; changed.append("截止日期") }
        } else if let rawTime = aiTrimmed(args["due_time"]), !rawTime.isEmpty {
            let base = updated.dueDate ?? Date()
            guard let parsed = aiParseDate(LumiLogic.dateKey(base), time: rawTime) else {
                return aiJSONResult(ok: false, message: "截止时间格式不对，请使用 HH:MM。")
            }
            if parsed != updated.dueDate { updated.dueDate = parsed; changed.append("截止时间") }
        }
        if let important = args["important"] as? Bool {
            let next = important ? 1 : 0
            if next != updated.priority { updated.priority = next; changed.append("重要程度") }
        }
        guard updated != match.todo else {
            return aiJSONResult(ok: true, message: "这件待办没有变化。")
        }
        updateTodo(updated)
        showToast("待办已更新。", symbol: "checklist")
        return aiJSONResult(ok: true, message: "已更新待办「\(updated.title)」。", payload: [
            "todo": aiTodoDictionary(updated),
            "changed": changed,
        ])
    }

    private func aiSetTodoCompleted(_ args: [String: Any]) -> String {
        guard let match = aiResolveTodo(args) else {
            return aiJSONResult(ok: false, message: "没有找到唯一匹配的待办。请先调用 list_todos 取得准确的 todo_id。")
        }
        guard let completed = args["completed"] as? Bool else {
            return aiJSONResult(ok: false, message: "缺少 completed（true 或 false）。")
        }
        setTodoCompleted(match.todo.id, completed: completed)
        let message = completed ? "已完成待办「\(match.todo.title)」。" : "已把「\(match.todo.title)」恢复为待办。"
        return aiJSONResult(ok: true, message: message, payload: ["todo_id": match.todo.id.uuidString])
    }

    private func aiDeleteTodo(_ args: [String: Any]) -> String {
        guard let match = aiResolveTodo(args) else {
            return aiJSONResult(ok: false, message: "没有找到唯一匹配的待办。请先调用 list_todos 取得准确的 todo_id。")
        }
        deleteTodo(match.todo.id)
        return aiJSONResult(ok: true, message: "已删除待办「\(match.todo.title)」。", payload: ["todo_id": match.todo.id.uuidString])
    }

    // MARK: - Timer

    private func aiControlTimer(_ args: [String: Any]) -> String {
        let action = (args["action"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        switch action {
        case "start", "resume":
            guard !state.timer.running else { return aiJSONResult(ok: true, message: "计时器已经在运行，无需再次开始。") }
            let mode = state.timer.mode
            toggleTimer()
            return aiJSONResult(ok: true, message: "已开始「\(mode.title)」计时。")
        case "pause":
            guard state.timer.running else { return aiJSONResult(ok: true, message: "计时器没有在运行，无需暂停。") }
            let mode = state.timer.mode
            toggleTimer()
            return aiJSONResult(ok: true, message: "已暂停「\(mode.title)」计时。")
        case "reset":
            resetTimer()
            return aiJSONResult(ok: true, message: "已重置本轮计时。")
        case "skip":
            let from = state.timer.mode
            skipTimer()
            return aiJSONResult(ok: true, message: "已跳过「\(from.title)」，当前为「\(state.timer.mode.title)」。")
        case "set_mode":
            guard let modeRaw = args["mode"] as? String, let mode = TimerMode(rawValue: modeRaw) else {
                return aiJSONResult(ok: false, message: "set_mode 需要 mode，可选 focus、short、long。")
            }
            guard !state.timer.running else {
                return aiJSONResult(ok: false, message: "计时器正在运行，不能切换模式；请先暂停或重置。")
            }
            guard mode != state.timer.mode else {
                return aiJSONResult(ok: true, message: "当前已经是「\(mode.title)」模式。")
            }
            setMode(mode)
            return aiJSONResult(ok: true, message: "已切换到「\(mode.title)」模式。")
        default:
            return aiJSONResult(ok: false, message: "action 可选 start、resume、pause、reset、skip、set_mode。")
        }
    }

    // MARK: - Settings + focus history

    private func aiUpdateSettings(_ args: [String: Any]) -> String {
        let current = state.settings
        var desired = current
        var changed: [String] = []

        if args["focus_minutes"] != nil {
            guard let value = aiIntValue(args["focus_minutes"]), (1...120).contains(value) else {
                return aiJSONResult(ok: false, message: "focus_minutes 必须是 1-120 的整数。")
            }
            if value != current.focusMinutes { desired.focusMinutes = value; changed.append("focus_minutes") }
        }
        if args["short_minutes"] != nil {
            guard let value = aiIntValue(args["short_minutes"]), (1...60).contains(value) else {
                return aiJSONResult(ok: false, message: "short_minutes 必须是 1-60 的整数。")
            }
            if value != current.shortMinutes { desired.shortMinutes = value; changed.append("short_minutes") }
        }
        if args["long_minutes"] != nil {
            guard let value = aiIntValue(args["long_minutes"]), (1...120).contains(value) else {
                return aiJSONResult(ok: false, message: "long_minutes 必须是 1-120 的整数。")
            }
            if value != current.longMinutes { desired.longMinutes = value; changed.append("long_minutes") }
        }
        if args["cycles"] != nil {
            guard let value = aiIntValue(args["cycles"]), (2...8).contains(value) else {
                return aiJSONResult(ok: false, message: "cycles 必须是 2-8 的整数。")
            }
            if value != current.cycles { desired.cycles = value; changed.append("cycles") }
        }
        if let value = args["auto_next"] as? Bool {
            if value != current.autoNext { desired.autoNext = value; changed.append("auto_next") }
        }
        if let value = args["sound"] as? Bool {
            if value != current.sound { desired.sound = value; changed.append("sound") }
        }
        if let value = args["notifications"] as? Bool {
            if value != current.notifications { desired.notifications = value; changed.append("notifications") }
        }
        if let value = args["haptics"] as? Bool {
            if value != current.haptics { desired.haptics = value; changed.append("haptics") }
        }
        if let raw = args["appearance"] as? String {
            guard let value = LumiAppearance(rawValue: raw) else {
                return aiJSONResult(ok: false, message: "appearance 可选 system、light、dark。")
            }
            if value != current.appearance { desired.appearance = value; changed.append("appearance") }
        }
        if let raw = args["accent_hex"] as? String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty || trimmed.lowercased() == "reset" || trimmed.lowercased() == "default" {
                if current.accentHex != nil { desired.accentHex = nil; changed.append("accent_hex") }
            } else {
                guard let hex = aiNormalizeHex(trimmed) else {
                    return aiJSONResult(ok: false, message: "accent_hex 必须是 #RRGGBB 格式，或传空字符串恢复默认。")
                }
                if current.accentHex != hex { desired.accentHex = hex; changed.append("accent_hex") }
            }
        }
        if let raw = args["font_choice"] as? String {
            guard let value = LumiFontChoice(rawValue: raw) else {
                return aiJSONResult(ok: false, message: "font_choice 可选 system、rounded、songti、kaiti、yuanti、heiti。")
            }
            if (current.fontChoice ?? .system) != value { desired.fontChoice = value; changed.append("font_choice") }
        }
        if let raw = args["chime_style"] as? String {
            guard let value = LumiChimeStyle(rawValue: raw) else {
                return aiJSONResult(ok: false, message: "chime_style 可选 soft、bright、crisp、deep。")
            }
            if (current.chimeStyle ?? .soft) != value { desired.chimeStyle = value; changed.append("chime_style") }
        }
        if let raw = args["hot_feed"] as? String {
            guard let value = LumiHotFeed(rawValue: raw) else {
                return aiJSONResult(ok: false, message: "hot_feed 可选 weibo、rednote。")
            }
            if (current.hotFeed ?? .weibo) != value { desired.hotFeed = value; changed.append("hot_feed") }
        }
        if let value = args["hot_enabled"] as? Bool {
            if value != current.hotEnabled { desired.hotEnabled = value; changed.append("hot_enabled") }
        }
        if let raw = args["language"] as? String {
            guard let value = LumiLanguage(rawValue: raw) else {
                return aiJSONResult(ok: false, message: "language 可选 zh-Hans、zh-Hant、en。")
            }
            if (current.language ?? .zhHans) != value { desired.language = value; changed.append("language") }
        }
        guard !changed.isEmpty else {
            return aiJSONResult(ok: true, message: "没有需要修改的设置，数据保持不变。")
        }

        for key in changed {
            switch key {
            case "focus_minutes":
                adjustDuration(.focus, by: desired.focusMinutes - current.focusMinutes)
            case "short_minutes":
                adjustDuration(.short, by: desired.shortMinutes - current.shortMinutes)
            case "long_minutes":
                adjustDuration(.long, by: desired.longMinutes - current.longMinutes)
            case "cycles":
                adjustDuration(.cycles, by: desired.cycles - current.cycles)
            case "auto_next":
                if state.settings.autoNext != desired.autoNext { toggle(.autoNext) }
            case "sound":
                if state.settings.sound != desired.sound { toggle(.sound) }
            case "notifications":
                if state.settings.notifications != desired.notifications { toggle(.notifications) }
            case "haptics":
                if state.settings.haptics != desired.haptics { toggle(.haptics) }
            case "appearance":
                setAppearance(desired.appearance)
            case "accent_hex":
                setAccentColor(desired.accentHex)
            case "font_choice":
                setFontChoice(desired.fontChoice ?? .system)
            case "chime_style":
                setChimeStyle(desired.chimeStyle ?? .soft)
            case "hot_feed":
                setHotFeed(desired.hotFeed ?? .weibo)
            case "hot_enabled":
                if state.settings.hotEnabled != desired.hotEnabled { setHotEnabled(desired.hotEnabled) }
            case "language":
                setLanguage(desired.language ?? .zhHans)
            default: break
            }
        }
        showToast("拾光设置已按你的确认更新。", symbol: "slider.horizontal.3")
        return aiJSONResult(
            ok: true,
            message: "已更新设置：\(changed.joined(separator: "、"))。",
            payload: ["updated_fields": changed]
        )
    }

    private func aiSetFocusStat(_ args: [String: Any]) -> String {
        guard let rawDate = aiTrimmed(args["date"]), let parsed = aiParseDayOnly(rawDate) else {
            return aiJSONResult(ok: false, message: "日期格式不对，请使用 YYYY-MM-DD。")
        }
        let date = LumiLogic.dateKey(parsed)
        let sessions = args["sessions"] == nil ? nil : aiIntValue(args["sessions"])
        let minutes = args["focus_minutes"] == nil ? nil : aiIntValue(args["focus_minutes"])
        guard sessions != nil || minutes != nil else {
            return aiJSONResult(ok: false, message: "请至少提供 sessions 或 focus_minutes。")
        }
        if args["sessions"] != nil, sessions == nil { return aiJSONResult(ok: false, message: "sessions 必须是整数。") }
        if args["focus_minutes"] != nil, minutes == nil { return aiJSONResult(ok: false, message: "focus_minutes 必须是整数。") }
        if let sessions, !(0...100_000).contains(sessions) {
            return aiJSONResult(ok: false, message: "sessions 必须在 0-100000 之间。")
        }
        if let minutes, !(0...1_000_000).contains(minutes) {
            return aiJSONResult(ok: false, message: "focus_minutes 必须在 0-1000000 之间。")
        }
        let old = state.stats[date] ?? DayStat()
        var updated = old
        if let sessions { updated.sessions = sessions }
        if let minutes { updated.focusSeconds = minutes * 60 }
        guard updated != old else {
            return aiJSONResult(ok: true, message: "专注记录没有变化。")
        }
        state.stats[date] = updated
        showToast("已更新这一天的专注记录。", symbol: "timer")
        return aiJSONResult(ok: true, message: "已更新 \(date) 的专注记录。", payload: ["date": date])
    }

    private func aiDeleteFocusStat(_ args: [String: Any]) -> String {
        guard let rawDate = aiTrimmed(args["date"]), let parsed = aiParseDayOnly(rawDate) else {
            return aiJSONResult(ok: false, message: "日期格式不对，请使用 YYYY-MM-DD。")
        }
        let date = LumiLogic.dateKey(parsed)
        guard state.stats[date] != nil else {
            return aiJSONResult(ok: true, message: "这一天本来没有专注记录。")
        }
        state.stats.removeValue(forKey: date)
        showToast("已删除这一天的专注记录。", symbol: "timer")
        return aiJSONResult(ok: true, message: "已删除 \(date) 的专注记录。", payload: ["date": date])
    }

    private func aiResetAllData() -> String {
        resetAll()
        return aiJSONResult(ok: true, message: "已按用户确认恢复拾光初始状态，全部日子、日记、照片备注、待办、专注统计与设置已重置。")
    }

    // MARK: - Date helpers

    private func aiParseDayOnly(_ value: String) -> Date? {
        let rawParts = value.split(separator: "-", omittingEmptySubsequences: false)
        guard rawParts.count == 3, rawParts[0].count == 4, rawParts[1].count == 2, rawParts[2].count == 2,
              rawParts.allSatisfy({ part in part.allSatisfy({ $0.isASCII && $0.isNumber }) }),
              let year = Int(rawParts[0]), let month = Int(rawParts[1]), let day = Int(rawParts[2]) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return nil }
        let check = calendar.dateComponents([.year, .month, .day], from: date)
        guard check.year == year, check.month == month, check.day == day else { return nil }
        return date
    }

    private func aiParseDate(_ dateValue: String, time timeValue: String) -> Date? {
        guard let day = aiParseDayOnly(dateValue) else { return nil }
        let trimmedTime = timeValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let hour: Int
        let minute: Int
        if trimmedTime.isEmpty {
            hour = 0
            minute = 0
        } else {
            let parts = trimmedTime.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2, parts[0].count == 2, parts[1].count == 2,
                  parts.allSatisfy({ part in part.allSatisfy({ $0.isASCII && $0.isNumber }) }),
                  let parsedHour = Int(parts[0]), let parsedMinute = Int(parts[1]) else { return nil }
            hour = parsedHour
            minute = parsedMinute
        }
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        let calendar = LumiLogic.calendar
        var components = calendar.dateComponents([.year, .month, .day], from: day)
        components.hour = hour
        components.minute = minute
        components.second = 0
        return calendar.date(from: components)
    }
}

private enum AIEventUpdateOutcome {
    case success(DayEvent, [String])
    case failure(String)
}
