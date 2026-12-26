# 拾光 Lumi · iOS 18 原生版

这是一个和 Windows / DSH 版并列的**独立 Xcode 项目**，不是网页套壳。界面全部用 SwiftUI 重写，目标是在 iOS 18 的 iPhone 上拥有苹果原生的手感、层次和动效。

> 项目位置：`lumi-ios/Lumi.xcodeproj`  
> Bundle ID：`com.lumi.moments`  
> 显示名：拾光 Lumi  
> 部署目标：iOS 17.0+（在 iOS 18 上运行最佳）  
> 版本：4.12（build 87）

## 已实现的 iOS 功能

- 今日页：大大的问候、实时「此刻」时钟（模拟钟 + 数字秒）、今日已过进度、联网校时；
- 首页主卡挑选：任意已添加的倒数日 / 纪念日都能成为主卡，也能恢复自动挑选；
- 自动轮换的「微光」鼓励语：每 16 秒换一句，可手动换一句，所有标签页都能看到；
- 今日热点（可选）：默认关闭、不会主动联网；主动开启后从 60s API 读取微博热搜，过滤明显负面词，每 30 分钟更新，也支持下拉刷新和手动刷新；
- 今日一句 + 联网拾句：本地 24 句兜底，点击「联网拾句」从 Hitokoto 获取一句诗词；
- 倒数日与纪念日：新建 / 编辑 / 删除、颜色、备注、精确倒计时、周年自动计算、闰日与未来日期处理；
- 专注计时：专注 / 短休 / 长休、循环轮数、暂停 / 继续 / 重置 / 跳过、自动开始下一段、今日与近 7 天统计；
- 本地通知：App 退到后台也会按时提醒；暂停 / 重置会取消待提醒通知；
- 外观：跟随系统 / 浅色 / 深色，跟随系统时自动适配；
- 触感反馈：点击、选择、完成都有对应 UIFeedbackGenerator；
- 数据：自动写入 Application Support 的 `state.json`，设置里可以导出备份与重置。

## 1.5 最终版新增与修复（2026-12-19）

### 4.12（build 87）· 注册验证码过期判断与重发

- **使用服务端有效期**：`/auth/code` 返回的 `expiresIn` 现在写入 `codeExpiresAt`；注册/找回密码提交前若本地已过期直接提示「验证码已过期，请重新获取。」且不发 `register` / `password/reset`。成功重发新码后清空旧验证码输入，避免用旧码提交。
- **错误文案**：服务端仍返回 `code_invalid` 时，会在本地过期时升级为「已过期」；否则说明“验证码不正确，或已超过 10 分钟有效期。请核对最新一封邮件，或重新获取。”`cloud.message(for:)` 同步更新；邮件摘要仍显示 10 分钟有效与 60 秒重发倒计时。修改邮箱、验证码、密码、新密码会立即清除旧错误，不再让红字留在已修改字段旁边。
- **验证**：`verify-15.py` **488 checks / 0 errors**（en / zh-Hant 各 1423 keys；新增 2 条 4.12 检查），tree-sitter-swift 35 文件 0 syntax errors；App/Widget 4.12/build87。真机需确认过期场景和重发。

### 4.11（build 86）· 应用锁宽限、注册状态保留与设置可读性

- **锁屏宽限**：`.inactive`（Face ID 弹层、控制中心、App 切换器短暂离开）只盖 `LumiPrivacyCover`，不再调用 `lockIfNeeded()`。只有真正 `.background` 才开始计时；普通使用 **120 秒**，登录/注册/找回密码界面 **300 秒**。超时后仍正常锁定。`Store` 新增 `automaticLockGrace` / `cloudAuthLockGrace` 两个常量，RootView 用可取消的 `backgroundLockTask` 并核验真实后台时长。这修复了「切到别的 App 取邮箱验证码 1–2 秒，回来马上重锁」。
- **保留注册页与输入**：锁屏 `fullScreenCover` 在设置 sheet 打开时让 SettingsSheet 自己呈现，不再由 RootView 覆盖并重建 sheet/NavigationStack；解锁后邮箱、验证码、密码、注册/找回 tab 都留在原处。SettingsSheet 内部也有 `LumiPrivacyCover`，宽限期间 App 切换器不泄露表单。锁屏在根视图显示时仍保留；切到多任务返回小于宽限不再弹出锁屏。
- **Face ID 白屏/二次 splash**：解锁成功时 `onChange(of: store.isLocked)` 立即清 `hideForPrivacy`；启动时已锁定则直接结束 `showSplash`，避免 Face ID 后露出 64pt Logo 遮罩和第二遍 splash。系统 Face ID 自身的白色提示层约 0.8 秒（系统控制）没有、也无法由 App 改色。
- **设置可读性**：SettingSheet 内 10.5/11/11.5pt 小字统一调大（10.5→12.5、11→12、9.5→11），设置组间距 16→19；字体选择的横向 ScrollView 改为 3×2 LazyVGrid，六个字体全部可见，不再裁掉最右「圆体」。
- **邮箱占位**：`TextField("", text:)` + 显式 `Text(verbatim: "name@example.com")` + `tertiaryLabel` 覆盖层，输入前是灰色示例，不再被系统 tint 渲染成蓝色已填值；VoiceOver 仍有「邮箱」标签。
- **验证**：`verify-15.py` **486 checks / 0 errors**（en / zh-Hant 各 **1421** keys）；tree-sitter-swift **35 个 Swift 文件 0 syntax errors**；GitHub Actions run **51900152012**（commit `7cfb533`）macOS-15 **BUILD SUCCEEDED**；App/Widget 均 **4.11 / build 86**；IPA **4,916,820 bytes**，SHA-256 `1F2D15EACFC5B823ADFC50362E91F236D8E40B5423EF7563CBAEFDEA1337A71B`。仍缺 iPhone 上对 Face ID、系统遮罩和邮件 App 往返的真机复验。

### 4.10（build 85）· 睡眠记录页适配 + 小光多图附件

- **睡眠趋势卡头部**：标题单独一行，「折线 / 柱状 / 表格」分段 Picker 移到下一行占满宽（移除固定 210pt 宽度）；汇总卡的「时间范围」Picker 也占满宽并保留无障碍标签。
- **趋势图 X 轴**：`sleepChartXAxisDates` 只从真实睡眠日期选刻度，7 天范围最多 4 个、全部/30 天最多 5 个，4 笔以内逐条显示；标签统一为 `M/d`（如 10/11），不再使用会挤成中文长日期的自动大小；绘图区用 `sleepChartXDomain` 在首尾各加至少半天（或多于 4% 跨度）留白，不裁掉第一个/最后一个点或标签。
- **Y 轴单位与平均线**：图表区上方显示「单位：小时」，折线模式下写明「虚线为所选范围的平均睡眠」；数值标签用纯数字，保留 `accessibilityLabel` 并补 `accessibilityValue`（记录数 + 平均睡眠）。
- **睡眠结构**：4 个阶段从窄屏横排改为自适应 `LazyVGrid`（iPhone 上 2×2，宽屏自动铺开）；每个阶段自带圆点、标签和可缩放的长时长，不挤压。
- **底部遮挡**：新增 `LumiLayout.sleepScrollBottomClearance = tabContentBottomClearance + 28`（160pt），仅睡眠页使用；其它 tab 的 132pt 布局不动。滚到最底时最后一条记录/备注留出更多空间。
- **文案**：睡眠截图入口改为「可选多张手表 / 手环的睡眠截图」，预填提示也说明可能有多张。
- **AI 多图附件**：`AIChatSheet` 的 `[PhotosPickerItem]` 可一次选多张（上限 6），之后可继续追加；按相册 identifier（无 identifier 时按数据 hash）去重，超量/读取失败提示且保留已成功的图片；每张有独立移除按钮、底部显示「已附 N 张」。分析中禁用选择/发送。`PendingAIPhoto` 保存 1400px 的压缩前 UIImage + Vision 摘要，按顺序处理，失败不清空已有附件。
- **发送与兼容**：发送时带文字或不带文字都可以；DeepSeek 请求 `content` 为一个文字 part + N 个 `image_url` part，仍用 `deepseek-flash`（无图仍 `deepseek-chat`）；首次同意页明确写「这次会把 N 张本机压缩的图片发给 DeepSeek Flash 识图」，确认前不发请求。保留 `attachmentImage:` 单图方法包装；`AIMessage` 新增 optional `attachmentCount` 与 local-only `attachmentThumbnails`，旧历史/旧单图消息可解码。新消息气泡显示全部小缩略图和「照片 · N 张」；旧消息仍按原「照片」标签显示。本地小光也把多张的 Vision 摘要聚合，并提示「这些照片已在本机读了一遍」。
- **云同步**：`attachmentCount` 作为元数据随 ai_chats 导出/回读；`attachmentThumbnails` 的 JPEG bytes **永不上传**，只在本机历史里保留（云回读以同 id 保留本地缩略图）。不改变 API Key / 同步范围。
- **静态验证**：`verify-15.py` **480 checks / 0 errors**（en / zh-Hant 各 **1420** keys），新增 4 项断言覆盖刻度限制、短标签、域留白、Picker 全宽、2×2 阶段、160pt clearance、多图选择/去重/计数、N 个 image_url part、旧字段/旧 wrapper 和缩略图不上云。tree-sitter-swift 解析 38 个 Swift 文件 0 syntax errors。
- **构建**：GitHub Actions run `51885724847`（commit `2686c3b`）macOS-15 **BUILD SUCCEEDED**；App 与 Widget 4.10 / build 85；未签名 IPA 4,901,297 bytes，SHA-256 `B8873640CA2D76A5E44928B0AB8894AD26A660C894CD24C6D8991B58FC476089`。睡眠页/多图选择仍待真机最终确认。

### 4.9（build 84）· 每日纸条提醒 + 通知权限可见性

- 新增「每日纸条」独立提醒：默认开，UserDefaults `LumiDailyNoteReminderEnabledV1`；`rescheduleEventNotifications()` 每天 **20:30** 加 1 条 repeating `UNCalendarNotificationTrigger`（identifier `lumi.dailyNote.1`，标题「今日纸条」，正文「停一下，写下今天的一句吧。」）；重新排程的删除前缀、guard 与 `eventBudget = 42 + requests.count` 预算都包含它，仍给日子/待办留额度且不超 63 + 专注 1 = 64。设置里放在「每日一句」旁边，关掉立即重排；重置全部设置时恢复默认 true。
- 新增 `LumiNotificationPermissionState`（unknown / notDetermined / allowed / denied）与 `@Published notificationPermissionState`：`requestNotificationPermissionIfNeeded()` 每次读取后写入真实状态；`refreshNotificationPermissionState()` 只读不弹窗，在 Settings `.onAppear`、RootView scenePhase `.active` 时刷新。当 `.denied`，消息提醒卡片显示「系统通知被关闭了」提示和「打开系统设置」按钮（`UIApplication.openSettingsURLString`），不会把被拒状态伪装成已开启；不再额外弹权限请求。
- 既有 iOS 通知继续保留：日子/纪念日 09:00 与 7/3/1 天前、强提醒额外 14/5/2、待办 10 分钟前/到点/逾期 5 分钟、每日一句每周 7 条 08:30、专注完成 `UNTimeIntervalNotificationTrigger`。
- `verify-15.py` **465 checks / 0 errors**（en / zh-Hant 各 1401 keys）；新增对每日纸条、权限状态、系统设置按钮及前台刷新的静态断言。

**构建（4.9）**：GitHub Actions run `51877218781`（commit `9afd095`）macOS-15 **BUILD SUCCEEDED**；App 与 Widget 均 4.9 / build 84；未签名 IPA 4,849,151 bytes，SHA-256 `2273F7FF92610B5E53D29FC9EE8A59F1BC85749A7020835D5BA2D4CC949437BC`。真机通知权限/每日纸条触发仍需你 iPhone 上确认。

### 4.8（build 83）· 用户端客服、站内通知与 15/60 天注销生命周期

- 新增 `Lumi/LumiSupportView.swift`。登录拾光云后，设置多出「消息与客服」卡片：**帮助与客服**打开一条用户唯一的纯文字客服线程，**消息与通知**打开站内通知；未登录时只显示登录入口，不拉数据。
- **客服**：`GET /support/thread?limit=50&before=` 读取并升序显示消息，支持 `hasMore` / `before` 向顶部分页；发送 `POST /support/messages` 使用 trim 后 1–2000 字文本，稳定 `clientMessageId` 重试复用（改字则换新 id），发送中禁用、失败保留草稿并可重试。进入/刷新后若有最新 `from:"support"` 消息，调用 `POST /support/read`（空线程不调用）并用服务端 `unreadForUser` 刷新，同时刷新通知未读。
- 客服消息只在当前线程；用户必须登录云账号。每 20 秒前台轮询最新一页，网络失败不动已显示的消息。所有消息气泡用现有主题/卡片，用户右、客服左，本地时间显示，危险信息提示和 44pt 触控。
- **站内通知**：`GET /notifications?limit=30` 存到 `LumiCloudManager.notifications`，`notificationUnreadCount` 驱动顶栏铃铛红点和设置「消息与通知」行。启动、登录后与前台均重启 25 秒轮询（只登录后；静默失败不骚扰）。通知列表有加载/空/错误重试、单行点按标已读（`POST /notifications/read {ids}`）、全部标已读（`{all:true}`），用服务端返回的 `unreadCount` 更新；`/support/read` 与通知已读以服务端联动为准。为保留草稿/焦点，轮询只用发布态和生成号合并最新列表，不重排用户正在编辑的页面。
- **注销生命周期**：云端中心底部新增危险「注销账号」，进入 `LumiAccountDeletionView`，先看 15/60 天说明，输入当前密码，再在系统确认框二次确认。`DELETE /auth/account` 按新契约 200 `pending_deletion` 解析；成功后只清本地会话/通知，不删 App 本机数据，显示 `LumiCloudDeletionOutcomeView` 列出 15 天用户恢复截止与 60 天永久删除时间（服务器时间为准）。`login` 解码顶层 `deletionCancelled` 并提示「已取消注销，账号已恢复。」；`403 account_deleted` 映射成短句，不再当密码错。旧的 15 天内自动恢复仍是服务端行为，客户端未拦截。
- **本地提醒审计（未改调度）**：iOS 现有 `rescheduleEventNotifications()` 会排：日子/纪念日当日 09:00 + 7/3/1 天前（强提醒再加 14/5/2 天）；有截止时间且未完成待办在截止前 10 分钟/到点/逾期 5 分钟（开启 Apple 日历同步后前两项由日历负责）；「每日一句」在每周一至周日 08:30 的 7 条重复通知；专注完成另有 `UNTimeIntervalNotificationTrigger`。请求权限只在 `.notDetermined` 时发起，并由「消息提醒」开关、启动重排触发。**发现/风险**：没有独立的「每日纸条 / 每日内容」定时提醒，只有「每日一句」；开关打开但用户已在系统里关闭权限时，启动路径不会把开关改回 off，也不提示（只有切换开关时才回写）；`scheduleTimerNotification()` 不复查权限。此次未改这些调度以免碰坏已有日期提醒。
- 静态检查：`verify-15.py` **463 checks / 0 errors**，en/zh-Hant 各 **1395** keys。新增 4.8 检查锁定客服分页/幂等/已读、通知红点与轮询、注销新语义。**尚未由我 push / 触发 GitHub Actions 构建；按分工由主代理统一构建。**

**构建（4.8）**：GitHub Actions run `51872952488`（commit `d46cb64`）macOS-15 **BUILD SUCCEEDED**；App 与 Widget 均 4.8 / build 83；未签名 IPA 4,834,247 bytes，SHA-256 `396E543DA477F683B789C93513A59A5CEC066BA2BA30DB9A798E1C5EF694120B`。仍需真机点击客服/通知/注销以确认体验。

### 4.7（build 82）· 不用 AppIntent：多块「那一天」用静态槽位分开选日子

- 4.6 的可编辑组件在真机「全能签」下出现编辑菜单，但选完日子后变为空白占位。用户不能换签名，所以 4.7 不再依赖 AppIntent 配置，改用**纯静态的固定槽位**。
- 保留原来的 `LumiCountdownWidget` 作为第 1 块（读取 App 内「那一天 · 默认显示」），新增 4 个静态 kind：`LumiCountdownWidgetSlot2`…`LumiCountdownWidgetSlot5`，画廊名「拾光 · 那一天 · 第 2 块」…「第 5 块」。用户可给第 1–5 块各选一个不同日子，每块在桌面单独添加，全部是 StaticConfiguration，**不经过 AppIntent，也不受全能签限制**。
- `AppState` 新增 optional `widgetSlotEventIDs: [String: UUID]?`（2–5），快照新增 optional `slotEventIDs: [String: String]?`；`Store.deleteEvent` 与「恢复自动选择」也清掉对应槽位。旧 state 和旧快照仍可解码。
- `WidgetSelectionView` 新增「多块『那一天』· 第 2–5 块」卡片，给每块提供「自动 / 各日子」胶囊；新槽位组件仍点「换日子」打开同一个 App 内选日页。旧的「日子清单」「专注」和 App 内选择不变。
- 4.6 的 `LumiCountdownEditableWidget` / `LumiDaysEditableWidget` 类型还在源码里，但**从 WidgetBundle 中移除**：全能签下选完会空白，不能再让用户添加。App target 的 AppIntents metadata 保留，等以后换签名方式时可重新启用。
- 指南改成：要显示多块不同日子，请添加名字带「第 2 块」到「第 5 块」的静态槽位，然后在本页给每块选；不要再用带「可编辑」字样的 AppIntent 组件。
- `verify-15.py` **453 checks / 0 errors**（en / zh-Hant 各 1330 keys）；新增静态槽位/状态/快照/移除失效描述符的检查。

**构建（4.7）**：GitHub Actions run `51868447472`（commit `4666c7e`）macOS-15 **BUILD SUCCEEDED**；App 与 Widget 均 4.7 / build 82；未签名 IPA 4,583,790 bytes，SHA-256 `67FA5B3E0E7314F753CD11A2E78B9EC0E837BAAB38C7E2D1593013062BA40098`。仍待真机确认静态槽位（它用的是 4.4 起一直能显示的 StaticConfiguration 路径）。

### 4.6（build 81）· 为每一块桌面组件单独选日子：新增「可编辑」AppIntent 组件

- 4.4 的「换日子」能打开 App 内选日页，但旧的是 StaticConfiguration：**所有同名组件共用 App 内的同一个默认选择**，长按也没有「编辑小组件」。用户要的是「第一块显示第一个日子、第二块显示另一个」。
- 新增两个**独立 kind** 的可编辑组件：`LumiCountdownWidgetEditable`（拾光 · 那一天（可编辑））和 `LumiDaysWidgetEditable`（拾光 · 日子清单（可编辑））。两者用仓库里保留的 `LumiCountdownConfiguration` / `LumiDaysConfiguration` 与既有 `AppIntentTimelineProvider`，由系统长按 →「编辑小组件」为每一块单实例保存日子、日期来源和样式；原来的 `LumiCountdownWidget` / `LumiDaysWidget` 静态 kind 保留，已放在桌面的组件不会变白。
- 把 `LumiWidgets/LumiWidgetIntents.swift` 同时加入 App target（`project.yml`）。构建产物核对：现在 **App 与 Widget 扩展两个 bundle 都有 `Metadata.appintents/extract.actionsdata`**；主 App 的 metadata 里也能找到两个 Widget configuration 类型。之前（3.3）只有扩展有、且沿用旧 kind，企业签名下日志是 `No AppIntent in snapshot(for:with:)` → 空白；这次用全新 kind + 主 App 也编译 intents，避免旧 kind 的配置缓存与新 descriptor 冲突。
- 设置里的「小组件」说明改成真话：旧的静态「那一天」「日子清单」仍只有 App 内共用默认；**要每块单独选，请在组件画廊添加名字带「可编辑」的组件，再长按 →「编辑小组件」**。轻点组件打开选日页的 `lumi://widget-pick` 路径不变。
- 版本 4.6 / build 81；`verify-15.py` **452 checks / 0 errors**（en 1323 / zh-Hant 1323）。静态检查新增：静态三件套仍在、两个可编辑 kind 使用 AppIntentConfiguration、intent 文件加入 App target。
- **尚需真机确认**：这台 Windows 没有 Xcode/设备；GitHub Actions 只能证明编译和打包通过。3.3 在同一「全能签」签名下 AppIntentConfiguration 曾空白，所以这次是一项修复尝试而不是已验证成功。若带「可编辑」的新组件仍空白，就是签名环境拦截 AppIntent，需要更换成能保留 AppIntents 的签名方式；不删旧静态版本可继续用原来的「换日子」。

**构建（4.6）**：GitHub Actions run `51865865913`（commit `1d31009`）macOS-15 **BUILD SUCCEEDED**；App 与 Widget 均 4.6 / build 81；未签名 IPA 4,568,954 bytes，SHA-256 `94B524E3DC288C4187D417DB33AAC9763457F7159F0E3F7ED88763F0BFB1711E`。

### 4.5（build 80）· 拾光云账号、自选八类同步、清除云端副本与版本更新

- **账号**：接入 `https://lumi.dyd20100909.online`（独立拾光云服务）。Settings →「拾光云」支持邮箱+密码+6 位邮箱验证码注册/登录、60 秒重发冷却、忘记密码验证码重置、退出登录；不要求用户名。access/refresh token 只存 Keychain（`WhenUnlockedThisDeviceOnly`），不在 UserDefaults、AppState 或备份里；access 1h、refresh 30d，自动刷新且旋转；401 会刷新后重试一次，网络/业务错误按 `error.code` 显示短句，不展示 JSON。
- **8 个可选类别**：日子与日记文字、睡眠记录、成绩记录、待办、每日小记、专注统计、偏好设置（白名单）、AI 聊天文字。账号级开关走 `/sync/settings`，`/sync/preferences` 只是数据类别；关掉不删已有云端副本。`/sync/manifest` 的 revision + 每类 SHA-256 baseline 驱动：只有本机改→上传；只有云改→拉取；两边都改→停在冲突页由用户选「使用云端」/「使用本机」；首次无 baseline 两边都有数据也必须选，绝不静默覆盖。state 保存、AI 消息变化、前台、网络恢复都会触发 debounce 同步。
- **跨端格式**：`LumiCloudCodec` 使用与 Windows/Android `cloud-model.js` 相同的字节字段。旧模型加 optional `syncID`（DayEvent/DiaryEntry/LumiTodo/LumiDailyNote/LumiSleepRecord/LumiGradeRecord/AIMessage），导出 `syncID ?? uuidString`；拉取按 syncID 或 UUID 找本地记录，非 UUID 字符串 ID 生成随机 UUID 并保存 syncID。旧 state.json、旧备份与 Codable 兼容。
- **照片保护**：`days` 只导出有文字的日记；不导出 `photoFileName`/`photoAssetID`/内嵌图片；拉取时同一 event.id + entry.id 的本地照片引用保留，且仅本机有照片的日记条目也保留。API Key、锁屏密码、Face ID、系统相册/照片备注、设备设置、运行中计时和联网缓存永不出现在 wire 数据中。
- **清除云端数据**：同步中心 →「清除云端数据」→ 只列出云端 rev>0 的类别 → 可多选/全选 → 二次确认。按 If-Match 删除；同时把所选类别同步开关设为 false（防止下一次自动再上传），本机记录保留；meta revision→0、hash→nil，重新打开开关后会再次上传。
- **版本与更新**：Settings →「版本与更新」读取 `https://lumi.dyd20100909.online/lumi/releases/ios/latest.json`；无缓存，按 `build > 80` 判断；404 `release_not_published` 视为暂无更新，不报错。有新版本时展示本地化更新说明、大小、日期；按钮「获取更新」只调用 UIApplication.open 打开 IPA 下载链接并说明未签名 IPA 不能由 App 自装，不写“已安装”。不做强制更新。
- **页面**：沿用 LumiTheme 卡片与字阶；Settings 新增「拾光云」与「版本与更新」入口；登录/注册/找回、同步中心、冲突选择、清除云端选择、更新页都有加载/错误/空态/成功态与 44pt 可点区域，新增字符串均已补 en / zh-Hant。
- **验证**：`verify-15.py` **451 checks / 0 errors**（en 1320 / zh-Hant 1320 keys）。GitHub Actions 构建见下方；云端登录/同步/清除/更新的 iOS 真机或模拟器点击验收尚未完成。设计复查后，清除云端列表不再向用户显示内部 `revision` 术语，只显示「云端副本」。

**构建（4.5）**：GitHub Actions run `51836188128`（commit `e35c211`，含设计复查修正）在 macOS-15 **BUILD SUCCEEDED**；App 与 Widget 均 **4.5 / build 80**；未签名 IPA 4,516,740 bytes，SHA-256 `BCEB45FB98890EB69A2F85861682DE6B1989907A3EE0BDADFE53B73D308D2601`。

### 4.4（build 79）· 桌面小组件选日：把入口做在眼前，并修复点按后可能不弹选日页

- 用户反馈的截图里，长按「那一天」只有「编辑主屏幕 / 移除小组件」，没有「编辑小组件」。原因仍是当前签名环境只能用 `StaticConfiguration`；3.3 已在同一签名下真机确认把组件切回 `AppIntentConfiguration` 会变成空白骨架，所以不能靠切回 AppIntent 来换这个菜单。
- **把「去 App 里选日」做成看得见、点得到的入口**：「那一天」小号/中号右上角显示「换日子」，「日子清单」小号/中号/大号右上角也显示「换日子」，用组件强调色。整块组件仍然绑定同一个 `widgetURL`；轻点右上角或任意空白处都会打开选日页。组件画廊说明也写明「轻点组件右上角『换日子』即可选择」。
- **修复 4.2 点按入口可能不弹页**：冷启动的闪屏、锁屏密码封面、已弹出的设置 sheet 都会占用 SwiftUI 的 sheet 呈现；此前 `onOpenURL` 直接设置 `showWidgetPicker = true`，请求可能被系统丢掉。现在 `RootView` 用 `pendingWidgetPicker` 排队：等闪屏结束、解锁完成；如果设置 sheet 正开着，先关闭它，420ms 后再弹选日页。
- 新增 `LumiShared/LumiDeepLink.swift`，App 与 Widget 共用同一个 URL 和 host 判断，避免以后改名时只改一边。
- 选日指南新增醒目的说明：长按菜单里不会出现「编辑小组件」是当前静态小组件与签名的限制；直接轻点组件右上角「换日子」即可。并修正旧文案里把小组件选日写成「主卡日子」的歧义：这里选的是小组件默认显示的日子，不是 Today 主卡。
- 版本 4.4 /79；`verify-15.py` **421 checks / 0 errors**（en 1206 / zh-Hant 1206 keys）；新增共享 URL、排队打开、两个组件 `widgetURL`、可见「换日子」入口和三语文案的静态契约。

**构建（4.4）**：GitHub Actions run `51821293263`（commit `1ca5cb8`）在 macOS-15 **BUILD SUCCEEDED**；App 与 Widget 均 **4.4 / build 79**；未签名 IPA 4,153,250 bytes，SHA-256 `F5B8CAC2BFD83D17243486918C871D3E20A3392DF7D8629BFDA9CF48059AB078`。

**模拟器深链冒烟**：额外 workflow run `51823102194`（iPhone 模拟器，iOS 18）通过：App 已启动时 `lumi://widget-pick` 打开「Widget days」选日页；`simctl terminate` 后再打开同链接也直接进入同一页，覆盖了冷启动闪屏路径。测试前按模拟器工具的标准做法预批准 `simctl openurl` 自定义 scheme（真实桌面点组件不经过这个系统确认），并剥离临时 checkout 里的设备平台 plist 字段后构建模拟器包。全新安装首次启动会另外弹系统通知权限框，这是系统弹窗，不属于选日页；选日页仍在其下方成功呈现。此测试验证的是链接 → 选日页路径，桌面小组件视觉本身仍需真机确认。

### 4.3（build 78）· 小工具页底部空白真正进入每个 ScrollView 内容

- 4.1/4.2 把 `ToolsTabView` 的 `.safeAreaInset` 从 84 提到 132，但用户 4.2 截图里「睡眠记录」最后一张卡仍被悬浮 TabBar 挡住：证明包在 `NavigationStack` 外层的 safeAreaInset 没有可靠传给 `NavigationLink` push 出来的页面。
- **4.3 把 132pt 直接放进每个 Tool 子页自己的 ScrollView 内容底部**：睡眠记录、成绩记录、待办、日期计算器、里程碑、倒数日相册、事件库、照片时间轴（非 tab 的 Tools 入口）全部补齐；Tools 首页也显式加。移除无效的 NavigationStack 外层 safeAreaInset，避免“有时有效”造成双倍留白。
- 睡眠/成绩页在原来 `.padding(20)` 之外再加 `LumiLayout.tabContentBottomClearance`（净底 152pt）；其它页底 padding 统一132pt。最后一张记录可以滚到玻璃条上方约一个完整 TabBar 高度，段落真正可滚动。
- 版本 4.3/78；`verify-15.py` **420 checks / 0 errors**（en 1205 / zh-Hant 1205），新增每页明显 padding 的静态契约，并禁止 SettingsSheet 再出现 `.safeAreaInset(edge:.bottom, spacing:0)`。

**构建（4.3）**：GitHub Actions run `51819015276`（commit `c5dc948`）在 macOS-15 **BUILD SUCCEEDED**；App 与 Widget 均 **4.3 / build 78**；未签名 IPA 4,147,063 bytes，SHA-256 `B261A08C47D915E25C7AE434147A433E4F0B32B038156A14C077156669929BA1`。

### 4.2（build 77）· 更清楚的 AI 发送前确认（可拒绝并继续用本机小光）+ 桌面小组件选日 + DeepSeek 余额

- **AI 知情同意改为更清楚的「发送前确认」**：标题不再像一整页法律条款，改成清楚的小节——由你决定是否附带、**一定会发送**、**不会发送**、预览摘要。
- **不再“不同意就用不了”**：新增「先用本机小光（不上传）」按钮。点后会切到本地模式（`LumiAIModeV1` 持久保存）、保留输入草稿、不记录云端同意、不发网络请求；重开 App 后仍保持本地模式。下次想用 DeepSeek 可随时切换。
- 同意仅在**实际发送**时记录；从小光工具栏进入「范围」并点「保存范围」不再被当成同意发送。确认文案明确：确认只出现一次，本地小光无需同意、不上传；额外补了英文 / 繁體中文。
- **桌面小组件「那一天」/「日子清单」直接轻点即可进入 App 内的选日页**：新增 `lumi://widget-pick` URL scheme、`RootView.onOpenURL`、从小组件 `.widgetURL` 直达 `WidgetSelectionView`；选定后立即刷新桌面组件，并给出「那一天将显示：X」反馈。设置里的「选择小组件显示的日子」仍然可用。
- **没有把静态小组件切回 AppIntentConfiguration**：3.3 已在真机上确认当前签名下 AppIntent 会让桌面组件空白，所以继续使用 StaticConfiguration（能显示），用点按直达 App 内选日来补上选择入口，避免再次白屏。
- **显示 DeepSeek 剩余余额**：保存 Key 后自动查询官方 `GET https://api.deepseek.com/user/balance`（Authorization: Bearer Key），在小光聊天顶部的「DeepSeek 余额」一行显示 `¥xx.xx` / `$xx.xx`，并带刷新按钮；余额查询只发 Key，不带任何拾光记录。Key 改动/清除会取消旧请求并清空余额；错误可点刷新重试，余额只在内存中，不写入备份。

**验证（4.2）**：`verify-15.py` **420 checks / 0 errors**（en 1205 / zh-Hant 1205 keys）；新增同意勾选只在实际发送时记录、拒绝切本地、深链/URL scheme/两个组件 widgetURL、官方余额接口与刷新按钮等契约检查。GitHub Actions 构建结果见 4.2 build 记录。

**构建（4.2）**：GitHub Actions run `51811278001`（commit `c1b3b71`）在 macOS-15 **BUILD SUCCEEDED**；App 与 Widget 均 **4.2 / build 77**；未签名 IPA 4,146,776 bytes，SHA-256 `86FE2435FD587F4D0A641D8AE4F088E16896D88448E07F1ED465A9BDFE3E9047`。

### 4.1（build 76）· 小工具页面底部缓冲修复，底部留白统一 132pt

- 反馈截图里的「睡眠记录」属于小工具导航栈：此前 `ToolsTabView` 只预留 84pt，而悬浮玻璃 TabBar + 底部安全区约需 126pt，导致最后一张记录/卡片被压在导航下面。
- 新增 `LumiLayout.tabContentBottomClearance = 132`；Today、倒数日、纪念日、时间轴、专注、**整个 Tools NavigationStack** 全部共用同一底部留白。`ToolsTabView.safeAreaInset` 从 84pt 提升到 132pt，因此睡眠记录、成绩记录、里程碑、相册、事件库等所有子页面一起修复。
- 这是底部缓冲区调整，不改变任何数据、倒计时或纪念日逻辑；iOS 的 `verify-15.py` 413 checks / 0 errors，新增针对共用 token 与 Tools 子页面继承的静态断言。

**验证（4.1）**：`verify-15.py` **413 checks / 0 errors**（en 1172 / zh-Hant 1172 keys）；GitHub Actions run `51804721453`（commit `e795411`）在 macOS-15 **BUILD SUCCEEDED**；App 与 Widget 均 **4.1 / build 76**；未签名 IPA 4,114,701 bytes，SHA-256 `5FBC9682B6DAFDB02800CCA616DF73D9BA223E1E924ABC3B02A3D139CA8B1488`。

### 4.0（build 75）· 倒数日到了，自动变成纪念日

- 一次性倒数日到日期/时间后自动把 `kind` 改成 `.anniversary`，原日期、时间、备注、照片、提醒与当天记录全部保留；马上以「已经 N 天 / 第 N 周年」继续显示，并出现在纪念日页。
- App 冷启动/导入备份时自动迁移旧数据；App 开着时 `tick()` 每次检查并迁移，切到纪念日分段并显示「倒数日「…」已到，已自动转为纪念日。」toast，同时重新排程通知。
- **没有设置每年重复的倒数日才会转换**；`annual == true`（如新年）和 `isAnnualCountdown` 的示例继续按年滚动，仍是倒数日。未来倒数日不变。
- 新增 `LumiLogic.promotePassedCountdowns(in:at:)`；`preparedState`/`tick` 调用同一函数；`verify-15.py` 增加 2 条契约检查。

**验证（4.0）**：`verify-15.py` **413 checks / 0 errors**（en 1172 / zh-Hant 1172 keys）；本机无 macOS/Xcode，GitHub Actions run `51799245371`（commit `de76ea0`）在 macOS-15 编译 **BUILD SUCCEEDED**；App 与 Widget 均 **4.0 / build 75**；未签名 IPA 4,114,033 bytes，SHA-256 `35386D87D60B59F91A98740AD4C698AC38FC9956D70C1045203C9E03880CC8E6`。`.github/workflows/build-unsigned-ipa.yml` 的 checkout/xcodegen/build/package/upload 全部通过。

### 3.9（build 74）· 睡眠截图代填 + 夜醒记录 + 旧睡眠不再被默认筛选藏起来

- 睡眠页新增「传睡眠截图，我帮你填」：打开小光并预填识别要求，选一张手表 / 手环的睡眠截图后由 `deepseek-flash` 读图；新增确认卡片保护的 `create_sleep_record` 工具，支持 `date + total_minutes`（只知道总时长时按 07:00 起床估算）或 `bedtime + wake_time`，并支持深睡、浅睡、快速眼动、清醒、半夜醒了几次、醒着的时间段、质量、备注。读不清或没有的数字不编造，先问用户。
- 睡眠记录新增可选 `wakeCount` / `awakePeriods`（半夜醒了几次 / 醒着的时间段）：编辑页可填，记录行显示；旧数据没有字段仍可解码。醒着时段最多 120 字，次数 0–99。
- **修复「小工具卡片显示有 1 条旧睡眠，打开后记录数却是 0」**：睡眠时间范围默认改为「全部」；当已有记录但当前 7 / 30 天筛选没有结果时，提示切到「全部」查看更早的记录，不再像数据消失。
- 睡眠表单显示根据入睡 / 起床时间算出的「总时长」；仍保留原始入睡、起床时间与睡眠质量输入。

**验证（3.9）**：`verify-15.py` **409 checks / 0 errors**（en 1170 / zh-Hant 1170 keys）；GitHub Actions run `51040453242`（commit `faebed3` → 远程 `2ec07b3`）**BUILD SUCCEEDED**；App 与 Widget 均 **3.9 / build 74**；IPA 4,113,021 bytes，SHA-256 `C03320BD3D68DDA9B2E63ED8F62EB1D330B647416230C809A11020A76BD3BD4A`。

### 3.8（build 73）· 小光真正识图：睡眠 / 成绩截图可直接读

- DeepSeek 模式下给「小光」附图片后，不再只发送本机提取的尺寸 / 明暗 / 色调：会把本机缩小后的 JPEG 以 `image_url` 内容块发给 **`deepseek-flash`**，模型可直接读取截图里的文字、数字、表格、睡眠阶段和成绩，并继续调用成绩 / 睡眠工具代记。
- 当前消息用多段 content（text + image_url，detail high），工具多轮请求中仍保留图片；带图请求使用 `deepseek-flash`，纯文字仍用 `deepseek-chat`。图片只在你主动附上并点发送时上传；本机模式仍然只做 Apple Vision OCR，从不上传。
- 本机 Vision 的 OCR / 场景摘要保留为旧消息上下文和本机模式使用，不再对外宣称「照片原图不会上传 / DeepSeek 看不到图片」。首次发送前的数据确认页、输入区的照片预览、隐私说明都改为明确告知：压缩图会随消息上传给 DeepSeek。
- 附上的图片在进入请求前以 JPEG 0.88 压缩成 data URL（页面缩略图仍限制在 1400px 内）；准备失败会提示换一张，不会悄悄只发文字。

**验证（3.8）**：`verify-15.py` **408 checks / 0 errors**（en 1159 / zh-Hant 1159 keys）；GitHub Actions run `51038380376`（commit `a786660` → 远程 `42f1981`）**BUILD SUCCEEDED**；App 与 Widget 均 **3.8 / build 73**。

### 3.7（build 72）· 睡眠阶段 + 小光解读睡眠

- `LumiSleepRecord` 新增可选 `deepMinutes / lightMinutes / remMinutes / awakeMinutes`：旧 state 与旧备份缺失时按「未填写」处理，不会解码失败；阶段总时长不能超过本次睡眠总时长。
- 睡眠记录表单新增「睡眠阶段（手表 / 手环，选填）」的深睡、浅睡、快速眼动、清醒分钟数；可照抄手表 / 手环数值，也可全部留空。
- 新增本机 `sleepScore`（0–100）：按总时长、深睡 / 快速眼动比例、1–5 星主观质量和清醒时间计算；只有存在阶段分项时才计算。算法与 Android / Windows 的 `sleepScore` 一致，并明确标注为参考评分、不是医疗测量。
- 睡眠页新增阶段结构卡（平均深睡 / 浅睡 / 快速眼动 / 清醒 + 平均参考评分）、表格与记录行显示分项和评分。
- 新增「小光解读睡眠」入口：打开小光时预填最近一次睡眠（含分项与参考评分），请它给出解读、睡眠评分与温和建议；新增只读工具 `list_sleep_records`（带 `score`，不编造缺失阶段）；手册同步说明「不是医疗诊断」。

**验证（3.7）**：`verify-15.py` **408 checks / 0 errors**（en 1152 / zh-Hant 1152 keys）；GitHub Actions run `51034906731`（commit `289f08e` → 远程 `e8bd970`）**BUILD SUCCEEDED**；App 与 Widget 均 **3.7 / build 72**；IPA 4,093,719 bytes，SHA-256 `00F4AD8F5576A1EE7EB64975FF6BF522D3D45D5B3802D0211E99167CCDEADCA3`。

### 3.6（build 71）· 成绩记录「小光代记」

- **成绩记录页新增「小光代记」入口**：打开小光聊天时预填「帮我记一条成绩：」，可直接说「数学期中 95 分，满分 100 分」；确认卡片确认后写入。
- **小光新增成绩工具**：`list_grade_records`、`create_grade_record`、`update_grade_record`、`delete_grade_record`。读取列表、按 `record_id` 修改/删除；创建与修改都要经过本地生成的确认卡片，模型不能绕过确认。
- 校验：`subject` 必填且最多 60 字；`title` 80 字、`note` 500 字以内；`full_score` 默认 100，`date` 默认今天；满分 > 0、得分在 0–满分之间；修改时只改传入字段。
- 小光的系统手册与建议问题同步加入成绩记录 / 小光代记；`get_app_overview` 返回成绩与睡眠记录数。新增用户文案补齐 en / zh-Hant。

**验证（3.6）**：`verify-15.py` **406 checks / 0 errors**（en 1119 / zh-Hant 1119 keys）；GitHub Actions run `51033074101`（commit `b13a105` → 远程 `a8f2ec1`）**BUILD SUCCEEDED**；App 与 Widget 均 **3.6 / build 71**。

### 3.5（build 70）· 每日多条纸条 + 睡眠记录 / 成绩记录（iOS 小工具）

- **今日纸条按日期分开了，一天可以写多条**
  - 新增 `LumiDailyNote`（`dayKey` 本地 yyyy-MM-dd + `text` + `createdAt`）和可选 `AppState.dailyNotes`；旧 `stickyNote` 单条数据在 `preparedState` 自动迁为「昨天」的一条往期纸条，不再无限期占据今天。
  - 首页 `StickyNoteCard` 用 30 秒 periodic `TimelineView` 取得当天 `dailyNotes(on:)`，可连续添加多条；点纸条可编辑，旁边 xmark 可删除；「往期」按钮打开按日期分组的 `DailyNotesHistorySheet`。
  - 旧 `stickyNote` 仍保留给备份 / AI；AI `set_sticky_note` 改为 `setTodayDailyNotes(text)`（替换今天那组纸条、不影响其它日期），widget 的 `stickyNote` 改用 `todayStickyNoteText`，不会继续展示过期纸条。
- **新工具：睡眠记录**（`小工具 → 睡眠记录`）
  - `LumiSleepRecord`：入睡时间、起床时间（DatePicker 日期+时间）、质量 1–5 星、备注；校验起床晚于入睡且不超过 24h；支持添加 / 编辑 / 删除，`AppState.sleepRecords` 自动入备份。
  - 概览卡显示平均睡眠、平均质量、记录数；范围可切近 7 天 / 近 30 天 / 全部；「折线 / 柱状 / 表格」三种呈现可随时切换，折线/柱状由 Swift Charts 绘制并带平均虚线。
- **新工具：成绩记录**（`小工具 → 成绩记录`）
  - `LumiGradeRecord`：日期、科目、考试/作业名称、得分、满分、备注；校验科目、满分>0、得分在 0–满分之间；可添加 / 编辑 / 删除，`AppState.gradeRecords` 自动入备份。
  - 概览卡显示平均得分率 / 记录数 / 最近一次，可按科目筛选；「折线 / 柱状 / 表格」分别显示按日期得分率趋势、各科平均得分率柱状图、全部成绩表。
- iOS `AppState` 新增字段均为可选，旧 state.json / 旧备份解码不变；新工具在 `ToolsListView` 添加两张入口卡。所有新文案补齐 en / zh-Hant（1114 keys）。

**验证（3.5）**：`verify-15.py` **404 checks / 0 errors**（en 1114 / zh-Hant 1114 keys）；GitHub Actions run `51022391382`（commit `858ca5b` → 远程 `16050dfb`）**BUILD SUCCEEDED**；App 与 Widget 均 **3.5 / build 70**；IPA 4,044,965 bytes，SHA-256 `3EA6107F18B2903F551561FA3ED971B391F381AB20E769B0D2547E14EDA70A18`。需用全能签覆盖安装。

### 3.4（build 69）· 回到可显示的 Static 小组件（AppIntent 在 3.3 仍空白）

- 3.3（恢复 AppIntentConfiguration）真机再次空白，证明「AppIntent 解析失败」不只是快照读不到：当前 全能签 企业签名下，即使动态 App Group 已修好、静态版已能显示真实数据，AppIntent 配置的 widget 仍不能正常生成。不要再把用户桌面能显示的组件切回 AppIntent。
- 3.4 把三个小组件**再次改回 StaticConfiguration**（使用已有 StaticProvider，kind 保持原名字与原描述），恢复 3.2 的可显示状态。3.3 改动中的指南、设置标题、AI 手册说明回到兼容模式版本（显示 App 内默认选择，不再承诺长按编辑）。
- **桌面编辑的替代入口**：App → 设置 → 桌面与锁屏 →「选择小组件显示的日子」设默认多日；「今天」的「切换主卡」设“那一天”显示哪一天。小组件会按这些默认值刷新。由于系统 AppIntent 配置器在此签名下不可用，长按「编辑小组件」里无法改单块内容，这一点是当前证书限制。
- 保留 3.0-3.2：自动发现的 App Group/keychain、Live Activity 重新发布与日志、原 kind、实况框、备份等。
- 3.3 的 AppIntent 版本记录仍作为失败实验保留在 README 历史里；3.4 当前可用。

**验证（3.4）**：`verify-15.py` **401 checks / 0 errors**（en 1054 / zh-Hant 1054 keys）；GitHub Actions run `50997365954`（commit `5c6af40` → 远程 `252a23a8`）**BUILD SUCCEEDED**；App 与 Widget 均 **3.4 / build 69**；IPA 3,836,378 bytes，SHA-256 `41F2FD7556BDE085F5A51E1C5B2F96061F0B0337A5835F9B3C6D7AF4F84A946C`。需用全能签覆盖安装。

### 3.3（build 68）· 恢复长按「编辑小组件」可选日子 / 样式

- 3.2 在真机确认：静态小组件已正常显示（截图显示圣诞节 5 天 / 天天开心；type data 正常），说明动态 App Group 的共享修复生效。但 StaticConfiguration 没有可配置参数，长按「编辑小组件」里不能选日子、日期来源、样式等，用户反馈需要恢复。
- 根因判断：2.9 的 AppIntent 失败发生在动态 App Group 修复之前，当时 widget 拿不到快照，导致 `LumiWidgetEntityQuery.entities(for:)` 返回空数组，AppIntent 默认值解析失败（日志 `No AppIntent in snapshot(for:with:)`）；现在快照读取已修复，AppIntent 应该能正常解析了。
- **3.3 将三个小组件恢复为原来的 `AppIntentConfiguration` + 原 `LumiCountdownProvider` / `LumiDaysProvider` / `LumiFocusProvider`**，并恢复原来的长按编辑说明文案、描述、设置入口标题和 AI 手册。三个 StaticProvider 留在源码中不再被 WidgetBundle 使用。
- 保留 3.0-3.2 的有效修复：动态 App Group / keychain entitlement 读写、Live Activity 前台重发与日志、原有 kind 名字、设置 / 数据安全等。
- 如果真机 AppIntent 仍失败，下一步会保留静态可用组件，同时把可配置版另起 kind 作为「可编辑」版本，避免再次把可用组件变白。

**验证（3.3）**：`verify-15.py` **401 checks / 0 errors**（en 1054 / zh-Hant 1054 keys）；GitHub Actions run `50586062303`（commit `ca6345e` → 远程 `e951b3e2`）**BUILD SUCCEEDED**；App 与 Widget 均 **3.3 / build 68**；IPA 3,840,471 bytes，SHA-256 `551985574D24BAD81DDFB2584DDED3B435CD45CAC22793A7A513138FB7D2E21F`。需用全能签覆盖安装。

### 3.2（build 67）· 3.1 白屏小组件与实况框 “No extension session” 修复

- 3.1 安装后的真机日志：
  - 桌面旧 widget 仍在请求旧 kind `LumiCountdownWidget` / `LumiDaysWidget` / `LumiFocusWidget`，但 3.1 已把 kind 改为 `…StaticV2`；一个 `StaticV2` 请求都没有。旧实例找不到 descriptor，于是显示成白块（不是之前骨架）。说明“换新 kind 强制刷新”的做法让已放置的小组件变成孤儿。
  - Live Activity 请求本身成功：`LumiLiveActivity: requested id=… state=active`，但 chronod 随后报 `[LumiActivityAttributes …] No extension session` → `timelineReloadFailed` → ActivityKit 结束并 dismissed，所以看不到实况框。3.1 没有有效 widget descriptor / extension session，与 kind 被改名的时间点吻合。
- 3.2 把三个 widget 的 kind **恢复为原名字**（`LumiCountdownWidget` / `LumiDaysWidget` / `LumiFocusWidget`），内部仍然是 StaticConfiguration + StaticProvider。这样已经放在桌面的旧实例能绑定回静态 descriptor，系统也会重新建立 extension session（供 Live Activity 使用）。
- 3.1 的静态配置 fallback、动态 App Group / keychain entitlement 读取、Live Activity init/foreground 重新发布与日志全部保留。
- 安装 3.2 后：直接回桌面看旧实例有没有恢复；若还显示占位/空白，长按删掉再添加一次（这次 kind 与原名称一致）。实况框：在「专注」页重新开始计时；日志有 `LumiLiveActivity: requested … state=active` 即已发出；如果仍有 `No extension session` 会继续抓。

**验证（3.2）**：`verify-15.py` **401 checks / 0 errors**（en 1054 / zh-Hant 1054 keys）；GitHub Actions run `50585428152`（commit `9ffe98e` → 远程 `4338fd34`）**BUILD SUCCEEDED**；App 与 Widget 均 **3.2 / build 67**；IPA 3,836,441 bytes，SHA-256 `CEAE9522681DD94B009AAB4C5F0C6606911404C6FF0DC873FD0050926457A71C`。需用全能签覆盖安装。

### 3.1（build 66）· 实况框 / 灵动岛检查与小组件缓存清理

- 用户要求“实况框、灵动岛和所有功能也检查一下”。检查 `LumiFocusLiveActivity` / `LumiActivityAttributes` / `NSSupportsLiveActivities=true` 及 Activity 生命周期：
  - `syncLiveActivity()` 原来只在开始 / 暂停 / 完成等计时操作时调用；App 重新启动或从后台回来时不会恢复已被系统 dismiss 的 Live Activity。现在 `LumiStore.init()` 和 `refreshWidgets()`（前台会调用）都会 `syncLiveActivity()`；只要 state.json 里计时仍处于 running / paused，打开 App 就能重新发布实况框。
  - 原来 `try? await Activity.request(...)` 和 `update` 结果全部被静默吞掉，无法排查。现在 request 成功会 NSLog `LumiLiveActivity: requested id=… state=…`，失败会 NSLog `request failed: …`，系统关闭实时活动时也会 NSLog `activities disabled in system settings`。
  - 调整专注 / 休息时长 / 轮次、恢复默认节奏后也调用 `syncLiveActivity()`，实时活动状态与暂停时显示保持一致。
  - `ActivityAuthorizationInfo().areActivitiesEnabled` 守卫、`NSSupportsLiveActivities`、Dynamic Island / 锁屏实况框视图和 `Text(timerInterval:)` 自走倒计时保持。
- 3.0 用 StaticConfiguration 后如果继续沿用旧 kind，chronod 在 kind 上缓存的失败快照任务（日志显示下一次重试可能在 1 小时后）可能继续让旧实例占位。3.1 三个 widget 换用全新的 kind：
  `LumiCountdownWidgetStaticV2`、`LumiDaysWidgetStaticV2`、`LumiFocusWidgetStaticV2`。
  这样重加小组件时会从全新时间线开始，不与旧的 AppIntent 失败任务冲突。
- 设置里小组件入口标题改为“小组件与实况框”，AI 手册同步更新为“当前兼容模式使用 App 内选择，不再在桌面单独编辑”，避免旧文案误导。

**验证（3.1）**：`verify-15.py` **401 checks / 0 errors**（en 1054 / zh-Hant 1054 keys）；GitHub Actions run `50584455813`（commit `b08349c` → 远程 `83e1b029`）**BUILD SUCCEEDED**；App 与 Widget 均 **3.1 / build 66**；IPA 3,836,290 bytes，SHA-256 `06A0CB4FB131E17A27DEF2C105E52A9CA7351FE691BDFB762ECCF5E599707F94`。需用全能签覆盖安装。

### 3.0（build 65）· 全能签证书下小组件全占位修复

- 真机日志（12:57:27，2.9 企业签名）确认：LumiWidgets 扩展 **能启动**（DVT applist 有 `com.lumi.moments.widgets`、proclist 有 LumiWidgets），但三个 widget 的 AppIntent 快照均失败：
  `VCVoiceShortcutClient unsafeSetupXPCConnection ... interrupted` → `INAppIntent linkAction No LinkAction` → `No AppIntent in snapshot(for:with:)` → `CHSErrorDomain Code=1101 "Returned view collection was either nil or empty."`，Chrono 重试后进入 failed，桌面一直系统占位骨架。
  说明不是扩展没签进去，也不是界面没启动，而是企业签名重签后 App Intents 解析这条链路失败。
- 三个小组件由 `AppIntentConfiguration` 改为 **`StaticConfiguration` + 新的 StaticProvider**，仍复用原 provider 的 makeEntry / view：
  - LumiCountdownWidget：默认显示 App 当前主卡日子；
  - LumiDaysWidget：显示 App 内「日子清单」已勾选的最多 5 个日子（等价原来的空 LumiDaysConfiguration：第 1 个 + 剩余 preferred）；
  - LumiFocusWidget：显示计时与今日统计。
  - `LumiCountdownConfiguration` / `LumiDaysConfiguration` / `LumiFocusConfiguration` 代码仍在，但已不驱动桌面 widget，因此 AppIntent 解析失败不会再拖住小组件。**代价：暂时不能在桌面长按单独编辑某块 widget 的日子 / 样式，只能通过 App 的「在 App 里选择小组件显示的日子」/ 切换主卡设置默认内容**；WidgetGuideView 及描述文案已同步改成当前真实行为。
- 顺带加强证书兼容：`LumiWidgetStore` 用 `SecTaskCopyValueForEntitlement` 读取当前签名的 `com.apple.security.application-groups` 与 `keychain-access-groups`：
  - App Group 不再只认 `group.com.lumi.moments`，会尝试当前签名实际授权的所有 group（全能签给的是 `group.8c137d…` 随机组）；
  - keychain 不再只写一个 probe 默认 group，会遍历 entitlements 里授权的候选 group 读写；读取取最新 updatedAt；
  - 日志 `LumiWidgetStore: appGroup=… keychain=… pasteboard=… shared=… groups=… keychainGroups=…` 可看哪条传输读到数据。
- 因为切换了配置类型，安装后请 **删掉桌面旧的占位小组件再重新添加**（或看新版本是否自动更新；若仍骨架就重加一次）。

**验证（3.0）**：`verify-15.py` **399 checks / 0 errors**（en 1053 / zh-Hant 1053 keys）；GitHub Actions run `50583887379`（commit `de114c9` → 远程 `4c22b5ce`）**BUILD SUCCEEDED**；App 与 Widget 均 **3.0 / build 65**；IPA 3,836,453 bytes，SHA-256 `E7327A42AEB4522FEE44DB102D2CD080D548A500F0C21D0C710BCF30E7865531`。需用全能签覆盖安装。

### 2.9（build 64）· 导出完整数据包卡顿、分享面板不弹出修复

- 用户反馈 2.8 点「导出完整数据包」时顿卡，而且分享 / 保存面板不弹出。
- 原因：导出按钮在 Button action（主线程）里同步调用 `store.exportFileURL()`：把整个 `AppState` + AI 历史 + 所有本地照片读盘 + Base64 编进约 6.7MB JSON，再写 tmp 和 App 内备份两份，然后才设 `exportShare`。重活把主线程占住，分享面板被延迟 / 无法及时呈现。2.8 新增自动保留一份备份后同步写两次，卡顿更明显。
- 改法：`LumiStore.backupExportSnapshot()` 在主线程只复制 `state` 与 AI sidecar（小对象）；`exportFileURL(state:ai:)` 改为 `nonisolated static`，在 `Task.detached(priority: .userInitiated)` 里完成 JSON 编码、照片读取、写 tmp + 写 App 内备份。完成后回主线程设置 `exportShare`，让系统正常弹「存储到文件」等分享面板。
- 导出按钮读取期间显示「正在生成备份…」+ 菊花，完成后自动弹分享面板；同一时间只允许一个导出任务，避免重复生成。分享的仍是 `.txt`（内容为 Lumi JSON）。
- 2.8 的「从 App 内最近备份恢复（无需选文件）」、备份自动留存在 Application Support、.txt 导出、旧 .json 兼容、后台导入、iCloud 等待等全部保留。

**验证（2.9）**：`verify-15.py` **397 checks / 0 errors**（en 1043 / zh-Hant 1043 keys）；GitHub Actions run `50561724936`（commit `ec3bb16` → 远程 `07de332d`）**BUILD SUCCEEDED**；App 与 Widget 均 **2.9 / build 64**；IPA 3,826,785 bytes，SHA-256 `926997D8C9230DDE3C531E8A289458267B69B3BC10121059ED8DAEC73B54CC60`。需用全能签覆盖安装。

### 2.8（build 63）· 文件选择器空列表的根治：App 内最近备份直达恢复

- 真机复现 + 日志/界面确认：点「导入备份」后弹出的文件选择器里**没有任何文件**，里面点了没反应；不是 `.json` / UTI / iCloud 未下载问题。导出后临时目录有完整备份（`tmp/lumi-full-backup-2026-12-20.txt` 6.7MB），但文件 App 里没有——`UIActivityViewController` 只是把文件交给分享面板，**不会自动保存到「文件」App**，用户没再选「存储到文件 → 保存」时，picker 里自然空。
- `LumiStore.exportFileURL()` 现在除了写 share 用的 tmp 文件，还同步写一份到 `Application Support/Lumi/Backups/lumi-full-backup-YYYY-MM-DD.txt`。每次导出都自动在 App 内保留最近备份。
- 新增 `LumiStore.latestLocalBackupURL()`：在 App 内备份目录 + tmp 中找最新的 `lumi-full-backup-*.txt/.json`（兼容升级前已导出的 tmp 文件，所以装完 2.8 立刻就能恢复）。
- 设置页数据区新增按钮「从 App 内最近备份恢复（无需选文件）」：直接读取最新的本地备份 → 后台解码 → 原来的确认弹窗；没有备份时提示先点「导出完整数据包」。
- 保留 2.7 的 .txt 导出、可导入旧 .json、始终可点的导入按钮 + `backupReadToken`、2.6 的 iCloud 等待 / 安全作用域、2.4 的后台解码。
- 说明文案新增：每次导出都会自动在 App 内留一份最近备份，不用再去「文件」App 找。

**验证（2.8）**：`verify-15.py` **396 checks / 0 errors**（en 1042 / zh-Hant 1042 keys）；GitHub Actions run `50560906577`（commit `12b64e2` → 远程 `6a1516ec`）**BUILD SUCCEEDED**；App 与 Widget 均 **2.8 / build 63**；IPA 3,821,731 bytes，SHA-256 `A45F99EAFC0E581918101EE15A312973F07085AEA16E3F13BC2A3125EFD59C1F`。需用全能签覆盖安装；旧数据已通过 USB 写回 2.6/2.7 容器。

### 2.7（build 62）· 备份导出改为 .txt、导入按钮不再被锁定

- **按用户要求把备份文件从 .json 改成 .txt**：`exportFileURL()` 写 `lumi-full-backup-YYYY-MM-DD.txt`，内容是同样的 UTF-8 JSON 数据包。`.txt` 在 iOS 文件 App / iCloud Drive / Quick Look / 各类文件 Provider 里都是可识别的基本文本，避免某些 Provider 把 `.json` 当成不可选 UTI。旧版 `.json` 备份仍能直接用 `[.data]` 选择并解码，旧版 raw AppState JSON 也仍兼容。
- **修复「导入按钮点没反应」**：2.4-2.6 在读取期间加了 `.disabled(isReadingBackup)`；若 iCloud 等待 / NSFileCoordinator 卡住，按钮会一直禁用、看起来像死掉。现在导入按钮保持可点；新增 `backupReadToken`，新选择会让旧读任务的结果作废，不会出现双重确认；`isReadingBackup` 仍然控制「正在读取备份…」与菊花显示。
- 保留 2.6 的修复：安全作用域在调用方持有、iCloud placeholder 最多等 40 秒下载完成、NSFileCoordinator 读、后台解码、失败阶段日志。
- 界面新增说明：备份是 `.txt` 文本，旧版 `.json` 也能直接选。

**验证（2.7）**：`verify-15.py` **395 checks / 0 errors**（en 1039 / zh-Hant 1039 keys）；GitHub Actions run `50559563868`（commit `bee7d1f` → 远程 `53dec5b9`）**BUILD SUCCEEDED**；App 与 Widget 均 **2.7 / build 62**；IPA 3,817,513 bytes，SHA-256 `88892C234A40B8135BADF54C9844FA46605B61936E43575711A29970F6B85B9D`。未自动安装（当前为全能签签名，需用户覆盖）；旧数据已通过 USB 直接写回 2.6 容器。

### 2.6（build 61）· iCloud Drive 备份下载等待与安全作用域修复

- 用户在 2.5 后仍无法选中 / 读取备份，怀疑签名。文件选择器本身不因签名（免费/企业证书）而拒绝其中文件；更可能是 iCloud Drive 文件是 **dataless placeholder**：2.4/2.5 调用了 `startDownloadingUbiquitousItem` 后立刻 `NSFileCoordinator` / `Data(contentsOf:)`，没有等下载完成，读取立即失败，再被当成「这个文件不是有效备份」。
- `readBackupFile` 现在在后台等待 iCloud 下载状态（`.ubiquitousItemDownloadingStatusKey`，最多 160 × 250ms = 40s，期间 UI 仍显示「正在读取备份…」）；完成后才 coordinate + read。若 initially `.current/.downloaded` 不等待。
- `startAccessingSecurityScopedResource()` / `stopAccessingSecurityScopedResource()` 现在在拿到 URL 后、进入后台任务之前的调用方成对执行（不再在 detached 内临时 start），消除线程归属 / 作用域时序差异。
- 新增 iCloud 状态日志：`LumiBackup: file scope=1`、`iCloud item initial status=…`、`iCloud wait finished status=…`、`coordinated read failed: …`。失败提示改为更明确的「如果是 iCloud Drive 里的文件，请在「文件」App 里等云朵下载完成后再试。」
- 2.5 的 `.data` picker 过滤与 picker 回调日志、2.4 的后台解码 / 进度 / 200 MB 限制保持。

**验证（2.6）**：`verify-15.py` **393 checks / 0 errors**（en 1038 / zh-Hant 1038 keys）；GitHub Actions run `50558610531`（commit `f16d94d` → 远程 `4fabc529`）**BUILD SUCCEEDED**；App 与 Widget 均 **2.6 / build 61**；IPA 3,818,286 bytes，SHA-256 `4BA0C8C1AD81FFAF37AF5F38456EEB28637DB7448108060FDB71C3BA356923AA`。需用全能签覆盖安装当前 `com.lumi.moments`；本轮 USB 未连接，未自动安装。

### 2.5（build 60）· 备份选择器点不到文件修复

- 用户反馈 00:17 左右在「导入备份」的文件选择器中**点不到备份文件 / 选中无反应**。2.4 的异步读取没有收到回调，说明卡在系统文档选择器放行文件这一步。
- `fileImporter` 的 `allowedContentTypes` 从 `.json` 改为 `.data`。有些经 iCloud Drive / 第三方文件 Provider 保存的备份文件会带 provider-specific UTI，不是严格的 `public.json`，原过滤会让文件在系统选择器里不可选；现在任何 data 文件都能被点击，真正的校验交给 `LumiBackupPackage`/`AppState` 的 JSON 解码。
- `handleBackupImport` 增加 `LumiBackup: picker returned N URL(s)` / `picker failed: …` 日志，下一次若仍点不到，可区分是选择器没有返回 URL（系统 picker 层面）还是选了文件后读取失败。
- 2.4 的异步读取 / 解码、进度提示、200 MB 限制、NSFileCoordinator、失败阶段日志全部保留。

**验证（2.5）**：`verify-15.py` **392 checks / 0 errors**（en 1037 / zh-Hant 1037 keys）；GitHub Actions run `50510323494`（commit `c5e87cf` → 远程 `dfa9df57`）**BUILD SUCCEEDED**；App 与 Widget 均 **2.5 / build 60**；IPA 3,815,735 bytes，SHA-256 `DD8BFFD4F7635F54144CB51AE3B4EE588E8015AD6BECA61659437D139C829E98`。需用全能签覆盖安装到当前 `com.lumi.moments`（本轮未用 Sideloadly 自动装，避免另装副本）。

### 2.4（build 59）· 备份导入卡死 / 导不进去修复

- 用户反馈「导入备份会很卡，导入不出去，导入不进去」。原 `handleBackupImport` 在文件选择回调的主线程上直接 `Data(contentsOf:)` 读文件、`JSONDecoder` 解析完整 AppState + Base64 照片 + AI 历史，并对照片备注做 PhotoKit 校验。照片多 / iCloud Drive 尚未下载时主线程长时间阻塞，轻则卡帧重则看门狗重启。
- `SettingsSheet` 现在：选择文件后立刻显示「正在读取备份…」和 ProgressView；用 `Task.detached(priority: .userInitiated)` + `NSFileCoordinator.coordinate(readingItemAt:)` 读取（iCloud 项先 `startDownloadingUbiquitousItem`）；再在后台用 `LumiStore.decodeBackup` 解码 / 校验；只在主线程拿回确认弹窗。`decodeBackup`、`isValidImportedState`、`removeUnavailableSystemPhotos` 都改为 `nonisolated static`，可安全从后台调用。完整包和旧版 raw AppState JSON 都支持。
- 重活期间禁用导入按钮，避免重复触发；读完 / 解码失败仍提示原错误，并新增 `NSLog`（仅计数 / 阶段，不含备份内容）如 `LumiBackup: read X bytes`、`decoded package=… photos=… skippedNotes=…`，下一次真机复现可直接抓设备日志确认卡在哪一步。
- 文件读入 / 解码仍用 `mappedIfSafe`，备份上限 200 MB、照片名安全校验、找不到系统照片的照片备注跳过等规则不变。

**验证（2.4）**：`verify-15.py` **391 checks / 0 errors**（en 1037 / zh-Hant 1037 keys）；GitHub Actions run `50509585843`（commit `d826caa` → 远程 `cb3ff464`）**BUILD SUCCEEDED**；App 与 Widget 均 **2.4 / build 59**；IPA 3,814,963 bytes，SHA-256 `67D0729D7DAD71C7BB7AAD9615C3010602143EEBD848ADCC816421DFF025B28D`。用户当前安装是全能签/企业签名（包名 `com.lumi.moments`），需用同一 全能签 覆盖安装本 IPA 才能保留该包名与数据；Sideloadly 会装成 `.A5XW97VAV9` 副本，因此本轮不自动覆盖。

### 2.3（build 58）· 点击延迟与帧预算第二轮复审

- **解除「每秒重算整页」的隐藏链路**：TopBar 原来持有 `@EnvironmentObject clock`，即使专注计时没运行也会因 `LumiClock` 每秒变化重新求值；现在拆出只供运行中计时器使用的 `TopBarTimerBadge`，TopBar 本身不再订阅时钟。`TodayGreeting` 改 `TimelineView(.periodic(by: 60))`，`CheerBanner` 改 16 秒 periodic（与文案切换节奏一致）。订阅每秒时钟的 leaf 从 9 个降到 7 个，首页三个贵组件不再每秒连带重算。
- **避免每次状态变化重刷颜色 / 字体**：`LumiTheme.setAccentHex` / `setFontChoice` 增加同值 early return，不再在每次 todo、toast、timer 状态变化时重建整组语义色并重复写 UserDefaults。
- **交互 / 动效复审**：按 Apple Design 的 response、interruptibility、reduced motion、frame budget 四项复核所有按钮与展开收起；按压即时反馈仍是 160ms 零 bounce `LumiMotion.press`，tab / numeric / toast / modal 令牌未变。Clock 60 fps 仍在启动 splash 后启动；时间轴后台构建、PhotoKit 并发闸门、NSCache 上限、触感预热也继续保留。按钮点击路径上移除了可避免的布局与对象失效工作，没有改写原本正确的模态、数字过渡和 Reduce Motion 语义。

**验证（2.3）**：`verify-15.py` **390 checks / 0 errors**（en 1036 / zh-Hant 1036 keys）；GitHub Actions run `50507651655`（commit `7aaebf0` → 远程 `961bbf7d`）**BUILD SUCCEEDED**；App 与 Widget 均 **2.3 / build 58**；IPA 3,801,180 bytes，SHA-256 `AE77D37C91B92190C9E6E21A3759A0F379DE84817BB9C3273BC6900ED1690749`。已通过 Sideloadly 覆盖安装到真机（2.3 / build 58）。

### 2.2（build 57）· 每日一句、逾期 5 分钟提醒与未办数量

- **每日一句**：设置 →「触感与反馈」新增独立开关（默认开，受「消息提醒」总开关与系统通知权限约束）。每天 **08:30** 推送一条来自本地 `LumiCopy.quotes` 的文案，按 **周一到周日 7 条 repeating weekday 通知** 轮换；无需每天打开 App，也不依赖网络。文案根据下一触发日 + 用户 `quoteShift` 选择。
- **逾期 5 分钟提醒**：未完成且有截止时间的待办，在截止后 5 分钟追加一条本地通知（即使 Apple 日历同步开启也会保留）；正文明确写「「%@」已经过了截止时间。你还有 %lld 条未办。」（N = 当时所有未完成待办数）。
- **通知预算重排**：每天文案占 7 个槽位、事件仍最多 42 条；所有待办提醒（提前 / 到点 / 逾期）在 requests 总数 63 以内（+1 专注计时 = 64 上限）。若 Apple 日历同步开启，提前 10 分钟与到点提醒由 Apple 日历负责，拾光的本地待办只保留逾期汇总；关闭同步时恢复本地提前 / 到点提醒。本地通知的备注摘要、重要待办 `.timeSensitive` 和触感预热保持 2.1 的改动。
- 自定义重置（忘记密码）会同时关闭日历同步、移除 Lumi 专属日历中的待办事件，并把每日一句恢复默认开；普通设置「重置所有数据」保留日历同步开关并自动重算。

**验证（2.2）**：`verify-15.py` **388 checks / 0 errors**（en 1036 / zh-Hant 1036 keys）；GitHub Actions run `50506912765`（commit `05624ce` → 远程 `b7f136c7`）**BUILD SUCCEEDED**；App 与 Widget 均 **2.2 / build 57**；IPA 3,797,892 bytes，SHA-256 `1B0FA23E63FE16768E9FE54745DCA1C82EF67E7EBE90AB4C5865E0D920995A28`。已通过 Sideloadly 覆盖安装到真机（2.2 / build 57）。每日一句/逾期通知的实际送达时间与 Apple 日历首次权限弹窗仍待用户真机确认。

### 2.1（build 56）· Apple 日历待办同步、提醒与触感收尾

- **待办写入 Apple 日历**：设置新增「Apple 日历」卡片。开启并授权后，有截止时间且未完成的待办会写入独立日历「拾光 Lumi · 待办」；每条事件带 **提前 10 分钟和到点的 Apple 日历提醒**，重要待办标题前加「重要 ·」，备注来自待办说明。完成、删除、清空截止时间或重置/导入后会自动更新 / 移除。关闭开关会移除该专属日历里的待办事件，不动其他日程；不会读取其他日历。
- **不重复提醒**：Apple 日历开启且权限正常时，待办的 10 分钟前 / 到点提醒由 Apple 日历负责，拾光不再为同一条待办重复发本地通知；其他日子提醒、专注计时提醒照常。关闭日历同步后自动恢复本地待办通知。
- **本地通知更清晰**：待办通知带上待办备注摘要，重要待办用 `.timeSensitive` 中断级别。
- **触感更跟手**：`LumiFeedback` 复用 `UIImpactFeedbackGenerator` / `UISelectionFeedbackGenerator` / `UINotificationFeedbackGenerator` 并在 `prepare()` 预热；启动、回前台、开启触感后预热 Taptic Engine，轻触反馈用 0.82 强度，减少点击和震动之间的延迟。
- **帧率与动效审核**：保留 2.1 前的 60 fps 扫秒时钟、启动 splash 期间暂停环境动画、时间轴后台构建、NSCache 有界缓存与并发闸门；复查了 80 处动画调用，继续按按下即反馈、无过度 bounce、Reduce Motion、避免主线程大计算的原则。启动、前景恢复与每个页面共用同一组动效 / 触感令牌。

**验证（2.1）**：`verify-15.py` **385 checks / 0 errors**（en 1032 / zh-Hant 1032 keys）；GitHub Actions run `50505801869`（commit `ab2942a` → 远程 `3e875453`）**BUILD SUCCEEDED**；App 与 Widget 均 **2.1 / build 56**；IPA 3,788,644 bytes，SHA-256 `82186369E6518F70CF282F7E95B07EC9063495807DE23A44F8A01F8015CD2CBB`。已通过 Sideloadly 覆盖安装到真机（2.1 / build 56）。Apple 日历权限弹窗、日历事件与 Alert 仍需用户在真机首次开启时确认（无法由 Windows 自动点击）。

### 1.5.34（build 54）& 1.5.35（build 55）· 日子清单可留空 + 单日焦点排版

- `LumiWidgetEntity` 新增 `__lumi_blank__`「不显示」实体。第 2～5 个日子改用 `LumiDaysEmptyOptionQuery`（候选 = 不显示 + 全部已保存日子），可以在系统「编辑小组件」里明确选择「不显示」。
- 第 1 个日子标题改为「第 1 个日子（必选）」；它在读取时始终保留：即使旧配置的 ID 已失效，也会回落到 App 的首选/首选清单第一个。第 2～5 个未设置时保留 App 默认的后续日子，显式「不显示」则跳过该槽位。
- **响应式排版（1.5.35）**：中号 / 大号只选到 1 个日子时，不再是列表里的一行孤字，而是整块变成单日焦点版：`GeometryReader` 按可用高度缩放 46–62pt（中号）/ 76–100pt（大号）的数字，标题 / 日期 / 天数标签同步放大，大号额外展示底部状态行和纸条。选 2–5 个恢复多日清单，大号字体与行距比中号更舒展。
- 小组件编辑器选项和 App 内「小组件」指南 / 选日页的文案同步说明：第 1 个必选，第 2～5 个可选「不显示」，只选一个日子会自动切到焦点排版。第 1 个选项标题缩短为「第 1 个日子（必选）」，避免系统编辑页出现过长的一行。

**验证（1.5.35）**：`verify-15.py` **381 checks / 0 errors**（en 1021 / zh-Hant 1021 keys）；GitHub Actions run `50504648086`（commit `a8b1484` → 远程 `a7432b59`）**BUILD SUCCEEDED**；App 与 Widget 均 **1.5.35 / build 55**；IPA 3,767,782 bytes，SHA-256 `D68610CBB14C56A496B860E771E591C055E3114C2C515C3B0CB247E06596A1FA`。已通过 Sideloadly 覆盖安装到真机（1.5.35 / build 55）。1.5.34 的「不显示」选项已被用户确认可见。

### 1.5.33（build 53）· 完整数据包备份、60fps 时钟与语音输入修复

- **完整数据包导出**：`exportFileURL()` 现在写 `LumiBackupPackage`（format `lumi-ios-full-backup`，version 1），含完整 AppState（日子、日记、待办、专注统计、设置、照片备注、小组件选择、联网状态）、`LumiPhotoStore` 内所有本机照片副本、AI 历史与 AI 分享开关。旧版 raw-AppState JSON 备份仍可导入。锁屏密码、Face ID、DeepSeek API Key 属于设备凭据，不写入备份；系统相册原图也不会被复制。
- **导入时剔除找不到照片的备注**：`decodeBackup` 批量用 `PHAsset.fetchAssets(withLocalIdentifiers:)` 校验 `photoNotes` 的 key 和日记 `photoAssetID`；找不到对应系统照片的照片备注直接跳过并回报数量，带文字的日记保留正文、只移除失效照片引用。导入原始 20 MB 限制改为 `LumiBackupPackage.maximumFileBytes`（200 MB）；本地照片名逐个校验为安全 `.jpg` 文件名。
- **聊天语音输入**：发送消息时立即停止录音（`stopDictationForSend`），清空 `speechBase`/`transcript`；识别回调只在仍录音时写入文本，并用 `speechDraftActive` 阻断发送后迟到的 transcript 把文字写回输入框；`startToken` 防止权限等待期间点发送后麦克风又自动启动。
- **时钟与动效**：`AnalogClock` 从 1 fps 恢复到 60 fps 连续扫秒，并重画为带渐变表盘、细描边、秒进度弧、渐变刻度、双色指针与中心轴的更细腻表盘；启动 splash 期间通过 `lumiTabActive` 暂停环境动画，不占用启动时的帧预算。按 Apple Design 的响应、克制、可中断、Reduce Motion 与帧预算原则复核了 80 处 animation/TimelineView 调用，保留按压缩放即时反馈、不过度使用 bounce、持续动画均带 Reduce Motion 降级。

**验证**：`verify-15.py` **380 checks / 0 errors**（en 1019 / zh-Hant 1019 keys）；GitHub Actions run `50502094149`（commit `7da8058` 对应远程 commit `6a1ea628`）**BUILD SUCCEEDED**；App 与 Widget 均 **1.5.33 / build 53**；IPA SHA-256 `83E00BC098FB20A650562149CABF4B1251C70B39E1F95D7E5BF6CE5965A11DF4`。已通过 Sideloadly 覆盖安装到真机（1.5.33 / build 53）。备份导出/导入与语音发送的交互仍需用户真机确认。

### 1.5.32（build 52）· 小组件真实打通、外部独立选日、忘记密码重置与时间轴减负

- **免费 Sideloadly 签名下的小组件数据通道真正打通**：App Group 被剥离后，旧的命名粘贴板在 iOS 18 也不可用；`LumiWidgetStore` 改为读写签名配置实际授予的共享 Keychain access group（Sideloadly 免费签名为 `TEAMID.*`），App Group 仍保留为付费签名优先通道。设备日志已不再出现 `-34018`，且用户实测「那一天」的「显示的日子」已列出 App 里全部纪念日 / 倒数日；`LumiWidgetEntityQuery` 仍直接提供全部日子，无需先在 App 里勾选。
- **「日子清单」每一块组件各自选日**：`LumiDaysConfiguration` 从可选数组改为 5 个独立的单日选择参数（第 1～5 个日子），在系统「编辑小组件」里一定可见可点；每一个桌面实例单独保存，互不影响。小号显示第 1 个，中号前 3 个，大号前 5 个；不选才回落到 App 里设置的默认清单。可添加多个「日子清单」做多套清单。
- **锁屏「忘记密码？」**：`PasscodeLockView` 增加入口与二次确认；`resetForForgottenPasscode()` 在保留「数据写入失败就中止」保护的前提下，清除锁屏密码、Face ID、全部日子 / 待办 / 专注 / 照片备注 / 聊天 / API Key / 本机照片副本并回到初始的拾光。
- **iCloud Drive 备份路径说明**：按系统限制，第三方 App 不能也无需收集 Apple ID 密码；当前免费签名不带 CloudKit 自动同步 entitlement。设置 →「数据与 iCloud 备份」明确指引用系统分享面板「存储到文件 → iCloud Drive」保存 JSON 备份，换机后用「导入备份」从 iCloud Drive 取回。
- **首页与时间轴减负**：模拟钟每秒 24 次整幅 Canvas 重绘降到与秒针文本一致的 1 次；时间轴的月份 / 日期 / 无障碍文案构建从主线程移到后台任务并加代次保护，避免大相册打开时间轴卡死或触发前台看门狗；PhotoKit 回调的续体闸门加锁，保证恰好恢复一次。

**验证**：`verify-15.py` **374 checks / 0 errors**（en 1013 / zh-Hant 1013 keys）；GitHub Actions run `50501180594`（commit `2a73004` 对应远程 tree `3a380a5e`）**BUILD SUCCEEDED**；App 与 Widget 均 **1.5.32 / build 52**；IPA 3,722,303 bytes，SHA-256 `D4D9FB55B8E3268B7DDEC6E66364BA6ADD1AE6056A7544A64729D63BCC7325ED`。已通过 Sideloadly 覆盖安装到真机（`com.lumi.moments.A5XW97VAV9`，版本 1.5.32 / build 52）。

### 1.5.27（build 41）· 真机体验反馈：时钟秒数、小红书热点、照片备注保存、待办通知

- **“此刻”时钟秒数不再断成两行**：秒数原先写死 `frame(width: 27)` 且没有 `lineLimit(1)`，在真机字体尺寸下 `:05` 会折成 `:0` / `5`。现改为不折行、可微缩的横向固定尺寸最小 40pt，并保持等宽数字。
- **小红书热点增加独立回退源**：保留 `60s.mizhoubaobei.top` 优先与 60s 三镜像，新增 `uapis.cn` 热榜接口；解析同时接受 60s 的 `data` 与 uapis 的 `list` 结构，并明确 `Accept` / `Cache-Control` / `User-Agent`。空态在失败时显示“暂时没连上热点服务，点右上角刷新再试一次；也可以先切到微博热搜”，不再只显示“还在路上”。
- **照片与备注保存后自动关闭**：`PhotoNoteDetailView.save()` 写入备注后调用 `dismiss()`；确认清除备注后也关闭，无需再手动点左上角关闭。
- **待办到点通知**：给未完成且带截止时间的待办排两种本地通知：截止前 10 分钟（若仍在未来）与到点；“待办提醒”标题/正文中英繁三语，通知总数与日子提醒共用预算（日子 42 + 待办 16 + 专注计时 1，低于 iOS 64 条上限），在新增/修改/完成/恢复/删除待办、开关通知、重置时重新排。需要系统通知权限开启。
- **验证**：`verify-15.py` **358 checks / 0 errors**（en 1003 / zh-Hant 1003 keys）；GitHub Actions run `50487770686`（commit `d92520c`）**BUILD SUCCEEDED**；App 与 Widget 均 **1.5.27 / build 41**；IPA 3,687,180 bytes，SHA-256 `B22BF0444DB0AFF8C6ED5C726763E296DC0F872D58911E0AB3FC90FCBE57E17A`。已通过 Sideloadly 覆盖安装到真机：**DB id 19 / ipa_id 17 / version 1.5.27 / failures 0 / known_ttl 7 天**。以上为源码/编译/安装验证，需用户在真机刷新确认热点与时钟效果。

### 1.5.26（build 40）· AI 照片引用真实校验与钥匙串收紧

- **AI 不再接受编造的相册 ID**：新增 `LumiPhotoLibrary.assetExists`，以 `PHAsset.fetchAssets(withLocalIdentifiers:)` 检查本机系统相册；`add_diary_entry`、`update_diary_entry` 的 `photo_asset_id` 以及 `set_photo_note` 的 `asset_id` 若在系统相册中找不到，在确认前直接返回错误。删除备注/旧引用仍允许，不要求资产还在。
- **DeepSeek API Key 钥匙串保护收紧**：写入由 `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly` 改为 `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`（仅设备解锁时可读、仅本机、不进备份）；下一次保存 Key 或覆盖安装后更新属性。
- **验证与安装**：`verify-15.py` **350 checks / 0 errors**（en 998 / zh-Hant 998 keys）；GitHub Actions run `50486052588`（commit `e31b812`）**BUILD SUCCEEDED**；App 与 Widget 均 **1.5.26 / build 40**，IPA 3,678,689 bytes，SHA-256 `BA3B26C724FB1AB16155705B253059E740C32B850C1E524FD9593AEB97EFA0FF`。已于 2026-12-19 20:26 通过 Sideloadly 安装到真机「天天开心（iOS 18.7.12）」，DB id 18 / version 1.5.26 / failures 0 / known_ttl 7 天；App 内逐项验收仍待用户确认。
- **剩余**：1,018 条审计未全部关闭。本轮仅补 0450 与 0468；审批卡全量三语/全文审核、update_settings 合并事务、对比度/动态字体/热区、数据加密等仍未完成。

### 1.5.25（build 39）· DeepSeek 发送前同意、上下文范围与 AI 写入长度校验

- **首次发送前必须主动同意**：DeepSeek 模式在未确认前不会发出网络请求。第一次点发送会先弹出「发送前，确认将发送的数据」页；点「同意并发送」才真正发送，取消则保留输入、不发请求。更换/清除 API Key 会同时撤销同意，下次需重新确认。
- **上下文范围四类开关 + 原文预览**：DeepSeek 模式工具条「范围」可随时打开数据范围页。分别控制自动附带的 **日子、日记与主卡 / 待办 / 照片备注 / 设置、专注与联网摘要**，每个开关持久化在本机；页面可展开「查看将发送的文本摘要」预览真实 `appContextSummary`（受开关影响），可复制检查。关闭某类后自动摘要不再包含该类的标题、备注或摘要文本；仍可在聊天里明确让小光查某一类（界面已说明）。
- **照片摘要可见**：输入框附上照片后，显示「原图不上传；下面的本机文字摘要会随消息发送」以及实际 Vision 场景与 OCR 摘要，不再只笼统写“已在本机提取”。原图不上传，API Key / 锁屏密码 / 面容信息不交给小光。
- **消息长度**：最多 4,000 字；超过时保留前 4,000 字并显示红色提示与 `n/4000` 计数（不自动发送），靠输入发送按钮仍会被前置校验拦住；不会出现服务端拒收却仍存入长历史的情况。
- **AI 写工具不再悄悄截断**：`create_event/update_event` 备注 >180、`set_sticky_note` >160、`set_photo_note` >1000、`create_todo/update_todo` 标题 >80 或说明 >500 时，在生成确认卡片前直接返回可读错误，不修改数据；`update_todo` 只传 `due_date` 时，确认卡片显示实际会沿用的旧时分（没有旧日期则 09:00），与执行器一致。
- **验证**：`verify-15.py` **347 checks / 0 errors**（en 997 keys / zh-Hant 997 keys）；GitHub Actions run `50485774161`（commit `0750f73`）**BUILD SUCCEEDED**。IPA 内 App/Widget 均为 **1.5.25 / build 39**，3,678,219 bytes，SHA-256 `9C6940607B6D1138F5DDA74A9706B1D20E4417DEABA2B23C22B3C7281BE84768`。1.5.25 尚未安装（构建时未检测到 iPhone）；上次真机安装为 1.5.23。
- **仍未完成**：1,018 条审计尚未全部关闭；例如审批卡标题/正文全量三语、审批卡全文/折叠审核、AI photo_asset 存在性校验、事件色对比度、动态字体 1.6× 封顶与部分 44pt 热区、数据静态加密等。

### 1.5.24（build 38）· 1,018 条 iOS 源码审计整改：3 个 P0 与首批 P1

- **P0｜「那一天」可以直接选任意固定日期**：`LumiCountdownConfiguration` 新增按组件实例保存的日期来源（自动 / 已保存的日子 / 固定日期）、日期选择器 `fixedDate`、可选名称 `customTitle`（trim 后最多 30 字）、每年重复 `annual`、显示口径（自动 / 倒数 / 正数已过）。固定日期不需要先在日子里建记录，日期库为空也能显示；与 App 内的默认主卡选择互不覆盖。日期统一按本地日历日、`startOfDay` 比较，年度日期当天全天保持“今天”，不因过了存储时刻而提前滚到明年；未来纪念日显示“还有 N 天”，起始日统一显示“今天”。WidgetGuide 文案同步说明固定日期入口。
- **P0｜重置真正清掉旧数据**：`resetAll()` 以 `save(creatingBackup: false)` 先写入全新的状态，不再把重置前状态复制成 `state.backup.json`；随后删除 `state.backup.json`、`state.before-import.json`、`state.corrupt-*`、全部本机照片副本，并清空聊天历史、未决 AI 确认、AI 模式与滚动记忆。写入失败时保持原数据并提示。重置弹窗现在明确列出会保留的锁屏密码、面容 ID 与 API Key。
- **P0｜先落盘，再删照片**：删除日子、在 AI 工具里删除/替换日记照片时，先立即保存新状态，保存成功后才删除旧照片；编辑器保存失败会保留表单并提示。`LumiPhotoStore` 新增安全文件名白名单与目录边界校验，导入备份里的 `../` 路径无法越界读取或删除；另加 20 MB 大小限制、事件/日记 ID 唯一性、时长/轮数/统计范围与照片文件名验证。
- **小组件 / 实时活动**：专注快照新增可兼容旧数据的 `paused`，暂停后小组件冻结剩余时间并显示“已暂停”，时间线在结束时刻追加过期 entry；实时活动/灵动岛的暂停、轮次、模式由 ContentState 的 language/mode/cycle 元数据重新本地化，不再持久化中文；动态岛 closure 显式返回 `DynamicIsland`。小组件语言兜底改为跟随设备，首次启动 App 也按 `Locale.preferredLanguages` 写入简中/繁中/英文。
- **日期、通知与专注**：年度倒数日按日历日比较，纪念日从起始日当天开始全天算“今天”；通知文本走 `L10n`，开启时检查真实系统授权并在被拒时关闭开关、解释去系统设置；重排引入取消 + generation 串行化，避免旧 Task 幽灵通知；优先给每个快到期日子当天提醒，再用剩余 56 条预算加提前提醒；切换语言会重排本地化通知；暂停的专注卡改用本轮 `totalDuration`，改短下一轮时长不会把暂停态误判成空闲。
- **隐私、密码与 AI**：换/清 DeepSeek Key 时自动清空旧聊天上下文，防旧会话发给新 Key；默认小光改为严格按 `event_id` 或唯一同名匹配，不再用第一个同名、也不从无效 ID 回退；AI 日期只接受严格 `YYYY-MM-DD` 与 `HH:MM`，纪念日不允许 `annual=true`；支持设备端语音识别时请求 `requiresOnDeviceRecognition`。锁屏密码是否启用以 Keychain 记录为准（修复仅 UserDefaults 残留导致永久锁死），连续 5 次失败后 30 秒起步的指数冷却（最长 300 秒）；App 进入 inactive 立刻显示不透明隐私遮层并上锁，保护切换器快照；启动不再自动请求第三方校时服务；关闭多窗口 Scene 支持，避免两个窗口写同一个 state。
- **本地化与分发**：新增 `Lumi/Localization/*/InfoPlist.strings`（相册/麦克风/面容/语音说明）、`LumiWidgets/Localization/*/Localizable.strings`（AppIntent 名称、描述、参数与枚举三语）、App 与 Widget 两份 `PrivacyInfo.xcprivacy`（不跟踪、无收集数据、声明 UserDefaults 与文件时间访问原因）；App 内“关于”版本更新到 v1.5.24。
- **验证**：`scripts/verify-15.py` **339 checks / 0 errors**，en 976 keys / zh-Hant 976 keys；GitHub Actions run `50485055324`（commit `80b1565`）**BUILD SUCCEEDED**，产物 App 与 Widget 均为 **1.5.24 / build 38**，IPA 3,635,714 bytes，SHA-256 `2A48BEC90F25BA0DC241ADF1DEBF5584BA11B59CDBF3313112CCDBB8FC95280B`；解包确认 PrivacyInfo、InfoPlist.strings、Widget Localizable.strings 均在包内，`UIApplicationSupportsMultipleScenes=false`。1.5.24 尚未安装到真机（当前电脑未检测到 iPhone）；上次真机安装为 1.5.23。
- **范围说明**：这是 1,018 条静态源码审计（3 个 P0 / 228 个 P1 / 668 个 P2 / 119 个 P3）的第一批整改，关闭全部 3 个 P0 并处理了与之直接相关的一批 P1；未宣称 228 个 P1 或 1018 条全部完成。尚未做的代表性项：小光发送前上下文预览/分类开关、审批卡完整本地化与全文审核、事件色对比度、动态字体去 1.6× 硬帽、AI 写工具全面长度前置校验、文件加密透明化、XCTest/真机帧率与 VoiceOver 验收等。

### 1.5.23（build 37）· 纪念日主卡显示“已经多少天”

- **首页主卡**：已开始的纪念日不再把“下一次周年”当作大数字，而显示“已经 N 天”；周年倒计时缩成数字下方的一行次级信息。底部显示“始于 <起始日>”，当天仍显示“今天 · 第 N 周年”，尚未开始的纪念日与倒数日仍保留原来的倒数方式。
- **首页日子清单与本地小光**：纪念日改用同一套 `elapsedDays`（起始日到今天的完整日历天数），不再和“还有 N 天”混用；小光的回答也按已走过天数复述。
- **小组件**：纪念日数字改用相同的已走过天数（例如 2026-10-19 到 2026-12-19 为 61 天），不再用 +1 的“第 N 天”数字；状态行同时给出真实的距下一次周年天数。
- **验证**：`verify-15.py` **297 checks / 0 errors**（en 961 keys / zh-Hant 961 keys），GitHub Actions run `50467070161` **BUILD SUCCEEDED**；App 与 Widget 均为 **1.5.23 / build 37**。已知计数示例：2026-10-19 → 2026-12-19 为 61 天。

### 1.5.22（build 36）· 三审 P1 与体验整改

- **失败可恢复**：`state.json` 先保留上一份成功状态；损坏/解码失败不再用示例数据静默覆盖，会保留 `state.corrupt-<时间>.json`、尝试恢复 `state.backup.json` 并弹窗说明。设置 → 数据与备份新增 **导入备份**（JSON，替换前二次确认；导入前状态另存 `state.before-import.json` 作回滚副本；尚不打包本地照片文件，界面已明确说明）。
- **日期不再漂移**：每个日子新增可选 `LumiDateStamp`（年月日时分）。切换时区后按壁钟字段重建 `date`，旧数据自动补 stamp；App 回前台也检查时区变化。
- **AI 写工具幂等**：每个成功的写入工具立即以“已执行：…”写入聊天历史，再继续下一轮模型对话；后续网络失败或关闭面板，重试者能看到已执行结果。关闭/停止聊天会取消在途 Task、解除等待中的确认并重置发送状态；审批浮层改为可聚焦模态，详情区可滚动，确认/取消按钮固定可见。
- **数据与安全**：Keychain 改密/改 API Key 先 `SecItemUpdate`、未找到才安全 Add；锁屏是否启用多存一个本地标记，读取失败按锁定处理；自定义密码先 trim 再哈希，验证兼容旧的未 trim 记录；删除日子同时清掉它的小组件选中；AI 删除日子、改专注统计统一走规范 ID/日期键。
- **三审 iOS P1 其他**：Dynamic Type 通过 `UIFontMetrics` 接入且限定 160% 布局上限；新增自适应 `accentForeground` 供小字/选中标记使用（75+ 处）；固定浅粉底的小组件在深色模式下强制浅色表面；编辑日子取消不再提前删旧照片文件；EventCard 不再整卡 tapGesture，详情改为独立 44pt 语义按钮。
- **交互、无障碍与动效**：按钮回弹、Focus 数字/进度、Today 卡片过渡、日历切月都尊重 Reduce Motion；照片网格/日历媒体卡加按压反馈；Toast 用 VoiceOver announcement；照片备注清除前确认；照片查看器加 VoiceOver 放大/缩小/还原自定义动作，关闭 44pt；DatePicker 有可读的用途标签；VoiceOver 下小字对比度、里程碑当天候选、日历视频圆点颜色等问题按审计修正。
- **小组件/专注/通知**：专注时长 15/25/45/60/90/120 等快捷chip；年度倒数日在小组件自己滚到下一次；纪念日相伴天数与倒数分开；小号组件支持经典/便笺/极简三样式；轻改专注组件/通知时状态立即纠正。App 回前台重建小组件快照；免费 personal-team 签名若被剥离 App Group，改用**同团队命名粘贴板**（不是系统剪贴板、不弹粘贴提示）兼容共享，设置中的小组件指南显示真实通道状态。
- **1.5.21 主功能**：视频强制 `.playback`/`.moviePlayback` 会话并开启音量；Tab 懒创建后常驻缓存（切回不再从顶部跳）、隐藏 tab 使用冻结时钟与活动标记、状态写入 180ms 合并；照片日记/相册缩略图全面异步；设置页移除全局 `@Published isSettingsPresented` 的失效；锁屏密码页重做（Apple 风圆形键盘/圆点/错误槽）；事件库 22 个主题、分类筛选、稳定 template ID、已加入按钮打开编辑而不是重复加入；首页新增待办摘要、完整待办页（增删改、截止日、重要、完成/恢复）；“本地小光”无 Key 可用且只读、不联网；DeepSeek 提示词加入拾光使用手册并接入待办读写工具；小红书热点顶部新增 LUMI EDIT 高级鼓励文案；关于页继续署名 Daniel 并加 Designed & developed by Daniel。

**验证**：`verify-15.py` 296 checks / 0 errors（en 959 keys / zh-Hant 959 keys），云端 Xcode 构建 run `50464773538` BUILD SUCCEEDED；最终 IPA App/Widget 都 1.5.22 build 36。当前机已安装的是 **1.5.21（build 35 中间候选；Sideloadly installations.db id 16，16:02:55，hash MD5 4ef10f6c…）**；**1.5.22 最终包尚未再安装到真机**（用户已拔线，待手机重新连接后覆盖安装；免费签名 7 天有效期）。

- **1.5.20 设置页懒加载再进一步**：Settings 的八张卡以前直接列在 `LazyVStack` 里（`appearanceCard; languageCard; ...`），这些 computed property 在父 body 构造时就会全部求值，`LazyVStack` 的懒加载帮不上。现在改成 `ForEach(Section.allCases) { sectionView($0) }` + `@ViewBuilder` switch，卡片只在真正进入屏幕时才求值，减少打开与滚动时的主线程开销。静态回归加入 Section/ForEach 契约检查。
- **1.5.19 设置页滚动卡帧修复**：`dataCard` 以前在 body 里 `if let url = store.exportFileURL()`，每次设置页 body 求值都会同步 JSON pretty-print + sorted keys 整份状态并写临时文件（LazyVStack 未滚到也会构造卡片闭包），状态大时卡主线程。现在导出改为点击「导出备份」时才生成，生成后弹系统 `UIActivityViewController` 分享；临时文件 JSON 用紧凑编码。另一个卡帧源是 `LumiInterfaceStyleBridge.updateUIViewController` 每次 SwiftUI 更新都强制 `top.view.layoutIfNeeded()`：现在 `setStyle` 只在 style 真变化时设置 override，并去掉同步强布局。
- **1.5.18 桌面小组件：在 App 里直接选要显示的日子**：设置 →「选择小组件显示的日子」新增独立选日页。「那一天」可设一个默认日子（横向小胶囊，不选则自动选最近未过的倒数日 / 纪念日）；「日子清单」可多选最多 5 个（中号显示前 3 个，大号前 5 个），选择会写入 AppState 与 App Group snapshot，widget provider 直接按选择的顺序显示；桌面长按单个组件 →「编辑小组件」的每实例配置仍然生效并优先于 App 默认值。App 启动时 `LumiStore` 会主动刷新一次 Widget snapshot（避免更新后未改数据时组件仍显示占位）。WidgetGuide 也有入口。
- **1.5.17 照片双指捏合 / 双击放大修复**：`ZoomablePhotoScrollView` 原来只在 SwiftUI 的 `updateUIView` 里设置图片框和 `contentSize`；全屏 cover 首次布局时 bounds 可能还是 zero，之后 bounds 到位却没有再触发 `updateUIView`，导致 `UIImageView` 仍按原图像素尺寸摆放、UIScrollView 的缩放基本失效。新增 `ZoomingImageScrollView` 子类，在 UIKit 的 `layoutSubviews` 里拿到真实全屏尺寸后再把 zoom view 的 frame / contentSize / 居中 inset 配好；`updateUIView` 与布局回调共用同一套幂等初始化。`viewForZooming`、6× 最大缩放、双击 2.6× / 再双击归位、惯性拖动与边缘回弹保持不变。静态回归增加 UIKit 布局生命周期断言。
- **1.5.16 全界面卡顿修复：秒针只更新时间，不再重绘所有页面**：旧实现把 `now` 放在全 App 共享的 `LumiStore` 上，每秒发布一次；任何用 `@EnvironmentObject` 观察 store 的视图都会失效，包括照片时间轴、日历、工具、设置等完全不看时间的页面。现在新建独立的 `LumiClock`（`@Published now`）并注入环境，`LumiStore.now` 退回普通只读快照。只有 8 个真正需要实时数字的小视图观察它：TodayGreeting、HeroCard、CheerBanner、MiniFocusCard、DaysCompactCard、EventCardView、FocusTimerCard、TopBar；`LumiStore.tick()` 只写独立 clock，不再触发全量视图刷新。另：事件卡片自己按 clock 计算 moment；倒数日 / 纪念日排序不再每秒重扫全列表；修复 `days.countdowns` 的 ScrollMemory key 被重复写到倒数日页、纪念日页缺 key 的问题。
- **1.5.15 首页更安静：时钟在前，纪念日在下一张**：参考开源 Apple HIG 参考技能 `tzzs/apple-design-skill` 的视觉层级、分组、简单性与系统字体规则，重新排了 Today：顶部只保留小号问候与日期，`NowCard` 紧接一张更大的时钟卡，随后直接是当前主卡纪念日（`HeroCard`）；微光、更多小工具、照片时间轴、句子、热点、专注等退到首屏之后。时钟卡压缩成 4 层信息：顶部「此刻 + 联网校时」、52pt 主时间与大号秒数、88pt 模拟表盘 + 日期/校时状态、底部细分日进度；删除原来的双行宣传标题、副标题、重复状态徽章、百分比标签旁边多余文案和 64pt 小表盘。纪念日卡去掉飘浮太阳、同心圆和星光装饰，只留柔和渐变与数字，保留切换主卡 / 调整日子。原来的两个全宽工具按钮合并为纪念日下方两个 56pt 小胶囊按钮。
- **1.5.14 修复小红书 / 微博切换时旧请求覆盖新内容**：刚开启热点（正在加载微博）就切到小红书，新的刷新会被 `isHotLoading` 拦住，旧微博请求完成后又覆盖结果，于是小红书像是“没连上服务器”。`performHotLoad` 现在记录 `requestFeed`，发现设置已变化就丢弃旧结果并立刻重新加载当前源；关闭热点后返回的旧请求也不会重新写回内容。Windows 端同一竞态也一并修复。
- **1.5.13 小红书热点恢复连接**：`60s.crystelf.top` 与官方 `60s.viki.moe` 的 `/v2/rednote` 路由因上游小红书限制返回 500，导致切换「小红书热点」后一直显示等待联网 / 更新失败。现在小红书改用多个 60s 公共实例依次回退，优先已验证可用的 `60s.mizhoubaobei.top`，并保留官方、`60s-api.viki.moe`、`60s.crystelf.top` 作为后备；只要任一成功就正常显示 12 条热点。微博源保持原有两个可用镜像不变。
- **1.5.12 切换底部标签不丢滚动位置**：新增 `LumiScrollMemory`，在 iOS 18 上用 `ScrollPosition` + `onScrollGeometryChange` 精确记住每个页面滚到了哪里。今天 / 专注 / 时间轴 / 小工具各自独立保存，日子里的倒数日与纪念日两个分段也分别保存；切走再切回会跳回离开的那一屏，不是回到顶部。滚动位置还会写入 `UserDefaults`，重开 App 后仍尽量恢复；时间轴要等相册异步读取完成再恢复，避免内容还没加载时被夹回顶部。iOS 17 保持原行为。
- **1.5.11 时间轴也可以看日历、按内容筛选**：时间轴顶部新增「时间轴 / 日历」分段。日历是完整月历（周一到周日按系统语言显示），每天用彩色圆点标出日子、日记、照片、视频、有备注、专注等记录；点一天打开「这一天的记录」，按当前筛选显示当天全部日子（可点进编辑）、日记文字、照片/视频卡片和专注统计。日历筛选：全部 / 日子 / 日记 / 照片 / 视频 / 有备注 / 专注。时间轴筛选：全部 / 照片 / 视频 / 有备注；点开视频可以原生播放，照片和视频都可继续写私有备注。
- **1.5.11 照片和视频都能放进日子里**：时间轴相册读取范围从只有照片扩展到照片与视频（视频缩略图有播放标记与时长）；事件的「照片与日记」系统选择器也可选照片或视频，并继续只引用系统相册资产、不另存副本。视频在时间轴页 / 日历当天记录里点开用原生 `VideoPlayer` 播放；照片仍保留 6× 捏合与双击缩放。
- **1.5.10 系统式照片查看**：全屏照片查看改为原生 `UIScrollView` 手势：双指捏合以手指位置为锚点缩放至 6 倍、放大后惯性拖动平移、边缘回弹、双击点按位置放大 2.6 倍 / 再双击复原。时间轴打开「照片与备注」后点大图进入全屏查看器；日子详情里的照片也升级为同一查看器。关闭按钮保留高对比的白叉 + 半透明黑圆，顶部有轻量手势提示。
- **1.5.10 时间轴崩溃与卡顿修复**：不再每次界面重绘（以及每秒时钟刷新）都为全部照片重新扫描备注和月份——现在由 `LumiTimelineBuilder` 预计算快照，只在日子 / 照片备注确实变化时重建；缩略图缓存从最多 180 张的无界字典换成 56 MB 的 `NSCache`，照片详情也改为 3000 px 上限解码，避免大图把内存撑爆。滚动时用 PhotoKit `startCachingImages` 自动预取前后窗口（前 24 张、后 6 张），窗口随可见卡片移动并回收旧缩略图；卡片消失时取消过期结果。另修复首页主卡「切换主卡」按钮被固定 70 px 截成「切…」的问题。
- **1.5.10 小光获得全部拾光数据的只读权限**：新增 23 个本地函数工具：可以读取概览、全部日子 / 日记 / 照片引用、全部设置、专注历史、计时器与照片备注；也可以提议修改日子与日记、删除、设置首页主卡 / 今日纸条 / 照片备注、控制专注计时、修改外观 / 语言 / 专注时长等设置、修正专注统计，甚至重置全部数据。锁屏密码、面容 ID 和 DeepSeek API Key 永远不对小光开放，也没有工具能改它们。
- **1.5.10 每次修改都必须先由你确认**：所有新增、修改、删除都会先在聊天内弹出一张本机生成的确认卡片，逐项写明「旧值 → 新值」（例如改名、改日期、删除哪一天及几条日记）。只有点「确认执行」/「确认删除」才会真正写入；点取消或关闭确认界面绝不会改变任何数据。确认卡片由真实工具参数生成，提示「只有点了确认，小光才会真正修改你的数据」；写入成功后小光才能继续组织最终回答。
- **1.5.10 对话管理**：每条消息旁都有轻量「…」菜单（也可以长按消息），可单独复制文字或删除这一条；顶部权限提示条右侧的「清空」会先弹出二次确认，再清空全部聊天记录，完全不影响日子、日记和照片备注。确认卡片、清空、复制 / 删除等按钮做成统一的圆角胶囊与高对比配色；Key 设置页也写明小光的权限、可读范围和不可访问项。
- **1.5.9 体验修订**：联网校时直接以手机系统时间为准，不再串行等待 timeapi.io，而是约 1 秒内并行核对苏宁授时毫秒接口、Cloudflare、iCloud、百度、腾讯的公共时间源（2.3 秒超时、RTT 中点补偿、中位数剔除慢/旧源），显示偏移和可信误差，并在到期 6 小时后自动轻量复核一遍。照片备注、日子编辑、设置、工具、小助手等所有弹窗的背景关闭 / 取消 / 完成 / 保存按钮统一为同一套胶囊样式；浅色强调色（薄荷绿、柠檬等）的实心按钮自动加深到白字可读的对比度。新增面容 ID 解锁（设置 → 隐私与保护，需先开锁屏密码）；「日子」分段改成带滑动胶囊苹果风圆角；新增薄荷绿、晴空、柠檬、樱花、薰衣草、珊瑚等日子颜色，并支持每个日子用系统 ColorPicker 自定义颜色；强调色预设增加薄荷绿、蜜桃、樱花、青柠、天空等 10 种。
- **底部时间轴与小工具标签**：底部入口改为「今天 / 日子 / 时间轴 / 小工具 / 专注」——倒数日与纪念日在「日子」里用分段切换合并，省出的位置给独立的「时间轴」和「小工具」。「小工具」标签直接放置照片时间轴、日期计算器、里程碑、倒数日相册和事件库。时间轴按拍摄时间用两列照片卡片展示系统相册；每张卡直接显示拍摄时间与你写过的备注摘要，有备注的照片带角标和「有备注 N」筛选；点开能看到照片日记里写过的文字，也可继续编辑照片私有备注。
- **可配置小组件**：新增 3 个 WidgetKit 组件类型——「那一天」可选择任意日子与经典 / 便笺 / 极简样式；「日子清单」可自选多个日子；「专注」可配置是否显示今日统计。覆盖小 / 中 / 大尺寸与锁屏圆形 / 矩形 / 行内；专注实况框和灵动岛继续保留。长按组件即可编辑，组件和实况框均有 **Daniel** 署名。
- **系统相册时间轴**：Today 页和「更多」里新增「照片时间轴」入口。通过 PhotoKit 直接读取已授权的系统相册并按拍摄月份分组，不把照片再保存一份；点开可查看原图与信息，并写一条只存在拾光里的照片备注（Keychain 之外的应用数据中按资产 ID 保存）。
- **锁屏密码**：设置 → 隐私与保护 → 锁屏密码。可开启 / 修改 / 关闭 6 位数字密码或 4–12 位自定义密码；应用回到后台后自动上锁，前台以全屏解锁门显示。密码只保存 Keychain 中的随机盐 + SHA-256 摘要，不进入备份。
- **小光 AI 升级**：语音输入使用系统 Speech 框架；可从系统相册选择照片，先用 iPhone 本地的 Vision 做场景分类与 OCR，再把摘要交给 `deepseek-chat`（原图不上传）。小光通过 DeepSeek 函数调用使用上面的 23 个工具读取全部数据；任何写入都不会直接执行，必须经过本机的确认卡片。
- **时间动画与设置页流畅度**：时钟改为按显示刷新驱动的 Canvas 连续秒针，数字秒使用固定宽度翻动；设置弹层打开时冻结背景 `now` 发布与热点请求、暂停时钟绘制，避免每秒重绘整个设置页。
- **完整语言切换**：设置 → 语言可选「简体中文 / 繁體中文 / English」，切换后立即作用于界面、日期、弹窗、可访问性标签与小组件；完整的 `en.lproj` / `zh-Hant.lproj` 字符串资源和动态格式条目随包提供。
- **其他修复**：修复「新年」循环倒数日跨年后自动滚到下一年；修复旧入口写着照片「保存副本」的问题；关于页显示最终版本与 Daniel 署名。

### 构建与静态回归

仓库的 GitHub Actions 工作流 `Build unsigned iOS IPA` 会使用 XcodeGen 重新生成工程，并在 macOS 15 云机器上执行 `xcodebuild`（iPhoneOS Release）后打包未签名 IPA。本机可用 Python 运行 `python scripts/verify-15.py` 做源码级回归：检查组件配置、PhotoKit 时间轴、Keychain 密码、AI 工具调用、三语资源完整性和版本一致性。

> 说明：Windows 无法本地跑 XCTest/SwiftUI；构建由云端 Xcode 编译器真实通过。安装到个人 iPhone 仍需要 Sideloadly / Xcode 使用自己的 Apple ID 签名；免费签名 7 天过期。未在真机上验证免费 Apple ID 能否启用 App Group，若签名受限，App 内功能和实况框不受影响。

## 苹果式动效（参考 emilkowalski/skills）

已把开源的 [emilkowalski/skills](https://github.com/emilkowalski/skills) 部署在工作区：

`D:\DeepSeek工作区\tools\emilkowalski-skills`

本项目阅读并应用了其中的 `apple-design`、`animate`、`review-animations` 三个技能，落地规则见 `DESIGN.md`。核心层：

| 交互 | 动效 |
| --- | --- |
| 底部标签切换 | 选中胶囊 `matchedGeometryEffect` 平滑挪动，内容 `.smooth(0.38s)` 淡入 + 8pt 上移 |
| 所有按钮按下 | `ButtonStyle` 即时缩到 0.96、轻微降透明度，松手用响应 0.22s / 阻尼 0.72 的弹簧回弹 |
| 倒计时与秒数 | `.contentTransition(.numericText(countsDown: true))`，数字滚动，不整卡闪跳 |
| 首页主卡 | 太阳光球 5.6s 缓慢呼吸，星芒错落，背景带极轻的渐变光晕 |
| 专注环 | 渐变色环形、呼吸光晕、5s 慢呼吸；完成时环轻弹一下并给成功触感 |
| 弹窗 | 原生 `.sheet` 的下拉、跟手拖动和关闭手势，`presentationDetents` + 圆角 + 拖拽手柄 |
| 提示条 | 顶部弹簧滑入、自动淡出 |
| 步骤切换 | 专注模式与外观选项都有滑动胶囊，不会生硬换色 |

无障碍方面：核心页面读取 `accessibilityReduceMotion`，系统开启「减弱动态效果」时会关掉循环/呼吸/缩放类动画，只保留快速淡入与必要的状态反馈。SF Symbols 图标会随 Dynamic Type 和浅/深色自动适配，浅色与深色分别配色。

## 在 iPhone 上构建、安装

> **重要**：当前生成项目的机器是 Windows，没有 Xcode、Swift 编译器或 Apple 签名工具，所以这里**无法编译、签名或直接写入 iPhone**。项目文件均已写好、图标已生成；真正安装需要在一台装有 Xcode 的 Mac 上执行，或者用远程 Mac / Mac 云主机。不能从 Windows 直接把未签名的文件装到 iOS 18 手机里。

### 需要准备

- macOS（建议 macOS 14.5 或更新）和 Xcode 16 或更新版本；
- 一根可以传数据的 Lightning / USB-C 线；
- 一部 iOS 18 的 iPhone；
- 一个 Apple ID（免费个人团队即可做本机调试，但签名 7 天后过期；付费 Apple Developer Program 可以签得更久）。

### 步骤

1. 在 Mac 的 App Store 安装 Xcode，打开一次并同意协议。
2. 把整个 `lumi-ios` 文件夹拷到 Mac，双击 `Lumi.xcodeproj`。
3. 左侧选择 **Lumi** 项目 → Targets 里选择 **Lumi** → **Signing & Capabilities**：
   - 勾选 **Automatically manage signing**；
   - 在 **Team** 下拉里选择你的 Apple ID（如果没有，点 Add Account 登录）；
   - **Bundle Identifier** 改成全世界唯一的值，例如 `com.你的名字拼音.lumimoments`（不要继续用默认的 `com.lumi.moments`，否则会报 signing 冲突）。
4. iPhone 用线连到 Mac，在手机上点「信任此电脑」。在 iPhone 的 **设置 → 隐私与安全性 → 开发者模式** 打开开发者模式（iOS 16 及以上），按提示重启。
5. 在 Xcode 顶部工具栏的目标设备里选择你的 iPhone（不要选模拟器），点 ▶ 运行。首次构建会下载资源并签名，等它完成。
6. 如果 iPhone 提示「未受信任的开发者」，到 **设置 → 通用 → VPN 与设备管理**，选中你的 Apple ID 开发证书，点「信任」。
7. App 出现在桌面后，即可断开连接独立使用。免费个人签名 7 天后需要重新连 Xcode 点一次运行来续期；数据保存在手机上，重新安装前请先在设置中导出备份，避免丢失。

### 命令行验证（Mac）

只编译模拟器版本（不需要签名，可用于先验证源码是否能编译）：

```bash
cd lumi-ios
xcodebuild -project Lumi.xcodeproj -scheme Lumi \
  -sdk iphonesimulator -configuration Debug \
  -derivedDataPath build/DerivedData \
  CODE_SIGNING_ALLOWED=NO build
```

真机可用 `xcodebuild -project Lumi.xcodeproj -scheme Lumi -destination 'platform=iOS,name=你的 iPhone' build`，但需要在 Xcode 里先选好 Team 和唯一 Bundle ID。

如果电脑装了 [XcodeGen](https://github.com/yonaskolb/XcodeGen)，也可以在本目录运行 `xcodegen generate` 从 `project.yml` 重新生成工程；直接打开已附带的 `Lumi.xcodeproj` 不需要 XcodeGen。

## 联网与隐私

- 今日热点：`60s.crystelf.top/v2/weibo`，失败时退到 `60s.7se.cn/v2/weibo`；
- 联网拾句：`v1.hitokoto.cn`，带柔和的诗词过滤；
- 联网校时：并行核对苏宁毫秒授时、Cloudflare trace、iCloud / 百度 / 腾讯公共 `Date` 头（2.3 秒超时），按 RTT 中点和不确定度取可信样本；只保存与手机时钟的偏差，不改系统时间；
- 只发普通 GET 请求，不带你的日子、纪念日、专注记录、账号或设备标识。今日热点只有手动开启后才联网，每 30 分钟最多请求一次，失败 2 分钟后才重试。

## 工程结构

```
lumi-ios/
├── Lumi.xcodeproj/            # 可直接用 Xcode 打开的工程 + 共享 Scheme
├── project.yml                # 可选 XcodeGen 配置
├── DESIGN.md                  # 从 Emil 技能落地的动效规范
├── Lumi/
│   ├── LumiApp.swift          # @main
│   ├── Models.swift           # 数据模型、日期 / 周年 / 倒计时逻辑
│   ├── Store.swift            # @MainActor ObservableObject：持久化、计时、网络、通知
│   ├── OnlineService.swift    # Hitokoto、timeapi.io、微博热榜
│   ├── Theme.swift            # 配色、字体、卡片、按钮、触感、环形进度
│   ├── RootView.swift         # 顶部品牌栏、浮动标签栏、Toast、页面切换
│   ├── TodayView.swift        # 今日页全部卡片
│   ├── PlanViews.swift        # 倒数日 / 纪念日列表、事件卡、编辑 Sheet、主卡选择
│   ├── LumiAITools.swift      # 小光 28 个读写工具（写入走确认门）
│   ├── LumiAIApproval.swift   # 写入前的本机确认卡片内容
│   ├── FocusView.swift        # 专注计时、统计、专注设置
│   ├── SettingsSheet.swift    # 设置页
│   └── Assets.xcassets/       # 1024px 无透明 App Icon、AccentColor
└── scripts/app-icon-ios.svg   # iOS 图标矢量源文件
```

## 构建状态

1.5.26 源码已在 GitHub Actions macOS 15 / Xcode 16 编译通过（run `50486052588`，BUILD SUCCEEDED；App 与 Widget 均 1.5.26 / build 40；`verify-15.py` 350 checks / 0 errors）。1.5.25（run `50485774161`，347 checks）和 1.5.24（run `50485055324`，339 checks）也已编译。**1.5.26 已于 2026-12-19 20:26 通过 Sideloadly 覆盖安装到真机：DB id 18 / ipa_id 16 / version 1.5.26 / failures 0 / known_ttl 7 天**。此前 1.5.23（id 17）、1.5.21（id 16）、1.5.20（id 15）等历史保留在交付报告。免费签名 7 天到期后需重新签名。

---

## 作者

设计、开发与维护：**Daniel**。
