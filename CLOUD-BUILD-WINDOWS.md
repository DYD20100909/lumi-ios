# 只用 Windows 安装 iPhone 的路线

当前工作流：

1. GitHub Actions 的 `macos-15` 云机器编译 `Lumi.xcodeproj`，产出**未签名 IPA**（`Lumi-unsigned.ipa`）；
2. 在 Windows 上使用 Sideloadly（或 AltStore）登录你的 Apple ID，把未签名 IPA 自签名并安装到通过 USB 连接的 iPhone；
3. 首次安装后，在 iPhone「设置 → 通用 → VPN 与设备管理」信任开发者证书。

## 必要条件

- GitHub 账号（用于运行云端 macOS 构建；工作流使用 `workflow_dispatch`，也可以推送到仓库触发）；
- iPhone 用数据线连接 Windows，解锁并点击「信任此电脑」；
- Apple ID（建议开启双重认证）。Sideloadly 会调用 Apple 的开发者签名服务；**不要把 Apple ID 密码发到聊天里**，在 Windows 应用界面里自己输入即可；
- 免费个人签名的应用 7 天后过期，需要重新签名安装；你的数据保存在手机应用沙盒里，通常重新签名覆盖安装会保留（但重要数据请先在设置里导出备份）。

## 步骤

1. 电脑安装 Apple Devices（Microsoft Store）或 iTunes，以便 Windows 识别 iPhone。
2. 打开 `https://github.com/login/device`，输入 `gh auth login` 显示的一次性设备码，授权本机 GitHub CLI。
3. 授权后运行 `gh repo create lumi-ios --private --source . --push`（在 `lumi-ios` 目录里），或让助手代为完成；然后在 GitHub 的 Actions 页面运行 **Build unsigned iOS IPA**，等待 macOS 构建完成并下载 `Lumi-unsigned-ipa` artifact。
4. Windows 安装 [Sideloadly](https://sideloadly.io/)（官网下载 Windows 版）；打开后用数据线连接 iPhone（信任此电脑），把 `Lumi-unsigned.ipa` 拖进 Sideloadly，输入你的 Apple ID 并开始。Sideloadly 会请求 Apple 的开发者签名、安装描述文件。
5. 安装完成后如手机提示未受信任：设置 → 通用 → VPN 与设备管理 → 对应的开发者证书 → 信任；然后打开桌面上的「拾光 Lumi」。

## 备注

- 如果 GitHub Actions 的第一次编译出现 Swift 编译错误，构建日志会在 artifact `xcodebuild-log` 里；把报错修复后重新运行即可。
- 这条路线取决于 Apple 当前对免费 Apple ID 侧载的政策，以及 Sideloadly 的可用性。它不需要 Mac，但比本地 Xcode 多了云构建和自签两步。
