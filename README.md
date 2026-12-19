# 拾光 Lumi · iOS 18 原生版

这是一个和 Windows / DSH 版并列的**独立 Xcode 项目**，不是网页套壳。界面全部用 SwiftUI 重写，目标是在 iOS 18 的 iPhone 上拥有苹果原生的手感、层次和动效。

> 项目位置：`lumi-ios/Lumi.xcodeproj`  
> Bundle ID：`com.lumi.moments`  
> 显示名：拾光 Lumi  
> 部署目标：iOS 17.0+（在 iOS 18 上运行最佳）  
> 版本：1.4.1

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
- 联网校时：`timeapi.io`，只保存与本机时钟的偏差，不改系统时间；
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
│   ├── FocusView.swift        # 专注计时、统计、专注设置
│   ├── SettingsSheet.swift    # 设置页
│   └── Assets.xcassets/       # 1024px 无透明 App Icon、AccentColor
└── scripts/app-icon-ios.svg   # iOS 图标矢量源文件
```

## 还差最后一步：Mac 上第一次编译

在 Windows 上只能完成源码、资源与工程文件，不能运行 Xcode / SwiftUI 编译器。第一次在 Mac 上打开时，如果 Xcode 报出任何编译问题，把红字报错原样发过来即可继续修；通过编译后，按上面的步骤就能装到 iPhone。

---

## 作者

设计、开发与维护：**Daniel**。

