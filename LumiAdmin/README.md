# 拾光 Lumi 管理台 · iPhone 独立 App

这是与「拾光 Lumi」主 App **分开的第二个应用**：独立图标、独立 Bundle ID、独立安装包。管理员可以直接在 iPhone 上登录处理用户、客服、通知与审计，不要求人在 Windows 电脑旁。它和主 App 共用同一个管理台 API（`https://lumi.dyd20100909.online`），使用独立的管理员 token。

- Bundle ID：`com.lumi.moments.admin`
- 显示名：**拾光管理台**
- 版本：**1.1.5 / build 7**
- 最低系统：iOS 17
- 图标：暖粉渐变 + 白色拾光星（`Assets.xcassets/AppIcon.appiconset`）

## 组成

- `Sources/LumiAdminApp.swift`：SwiftUI `@main`。
- `Sources/AdminRootView.swift`：原生启动过渡（标志、暖光晕、弹簧入场）、加载失败重试页、按压缩放反馈；`accessibilityReduceMotion` 开启时只做淡入。
- `Sources/AdminWebView.swift`：`WKWebView` + 本地文件加载、加载状态回调、外链交 Safari、默认持久化网站数据；原生触感桥（选择 / 确认 / 图标轻触）；按产品要求全局锁定 1x：`minimumZoomScale=maximumZoomScale=1`、`bouncesZoom=false`、`pinchGestureRecognizer?.isEnabled=false`（同时页面 viewport 为 `maximum-scale=1,user-scalable=no`）；应用内字号与按钮不受影响，16px 表单规则保留。
- `Web/`：从 `D:\DeepSeek工作区\lumi-admin` 用 `scripts/build-classic.mjs` 生成的**经典单脚本包**（`index.html` + `bundle.js` + `config.js` + `styles.css` + assets）。WKWebView 的 `file://` 下 ES module 加载会被 `file` CORS 规则拦住；单脚本包已在 Edge 的 file origin 登录 smoke 中验证，离线能打开登录页，登录后直接请求正式 HTTPS API。它作为 folder reference 打进 app 包，不需要部署管理台网站、不需要电脑开服务器。
- `app.js` 的 `lastAnimatedRoute` 仅在**路由真的变化**时给 `.workspace` 加 `is-arriving`；轮询/已读/搜索刷新不重播。`styles.css` 的 `workspace-enter` 只动 opacity + transform，240ms 用现有 `--ease-out`，子元素有 36/64ms 的短延迟；`prefers-reduced-motion` 下按现有媒体查询关闭运动。
- 管理员凭据**不在**包内，也没有默认密码。登录页严格只通过 HTTPS 提交给 API。

## 构建

GitHub Actions：`.github/workflows/build-lumi-admin-ipa.yml`（`workflow_dispatch` 或 push `LumiAdmin/**`）。流程：checkout → xcodegen → `xcodebuild -scheme LumiAdmin -sdk iphoneos CODE_SIGNING_ALLOWED=NO` → 打 `Payload/LumiAdmin.app` 的未签名 IPA → upload artifact `Lumi-Admin-unsigned-ipa`。

本地没有 Xcode 时靠该 macOS runner 编译；本机只做静态/文件检查与 Swift 语法预检。

## 安装（iPhone）

1. 从最终交付拿 `Lumi-Admin-iOS-1.1.5-unsigned.ipa`（或 Actions 的 `Lumi-Admin-unsigned-ipa` artifact）。
2. 用你的签名工具（全能签等）签名并安装；这是**第二个 app**，不会覆盖主「拾光 Lumi」。两个 app 的 Bundle ID 不同。
3. 打开「拾光管理台」，用管理员邮箱和密码登录（同一套 `lumi-admin-account`，不要用普通用户账号）。
4. 不勾「在设备上记住登录」时默认只存 sessionStorage；勾选才会把 refresh token 存到 app 的 WKWebView localStorage。共用手机用完请退出登录。

## 能做什么

完整管理台功能都用同一份 SPA：概览、用户搜索/筛选/详情、15/60 天注销与恢复、客服线程/回复、通知已读、操作审计。只显示账号元数据、同步分类的用量摘要、客服消息与操作日志；**不显示**日记、AI 对话、待办内容、照片、密码、Token、验证码或 IP。
