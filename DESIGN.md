# 拾光 iOS · 动效与苹果审美准则

这些规则来自工作区中已部署的 [`emilkowalski/skills`](../tools/emilkowalski-skills)（`apple-design`、`animate`、`review-animations`），并结合原生 SwiftUI 做了取舍。

## 动效原则

1. **先有原因，再有动画**：所有动画只为反馈、空间连续、状态变化或防止突兀；不为装饰给高频操作加动画。
2. **按下即有反馈**：`LumiPressStyle` 在 `configuration.isPressed` 时立刻缩放到 0.96 / 降低透明度，松手弹簧回弹；同时用对应轻微触感。
3. **弹簧可中断**：交互状态变化统一用 `.snappy` / `.smooth` 或短弹簧，由当前屏幕上的状态驱动，不从头重播长 keyframe。
4. **克制时长**：页面切换 0.38s；标签胶囊 0.32s；按钮回弹 0.22s；数值过渡 0.25–0.36s；弹层交给系统 `.sheet`。
5. **来源与去处在视觉上连续**：选中标签用 `matchedGeometryEffect`；卡片中数字变化用 `.contentTransition(.numericText)`；sheet 从屏幕底部由用户手势接管。
6. **GPU 友好**：只对 `transform` / `opacity` / 原生 shape trim 做动画；不手写高度动画、不自己画模糊运动路径。
7. **少而慢的环境动效**：只有首页光球（5.6s）和专注呼吸光晕（3s）持续呼吸，且都 `repeatForever(autoreverses: true)`，不抢阅读。
8. **触感与造成的结果同步**：轻点用 light impact，选项切换用 selection，完成用 success notification；在 Store 改变状态时触发，而不是随机触发。
9. **减弱动态效果**：`accessibilityReduceMotion` 为真时停止光球漂浮、呼吸、LiveDot 脉冲、完成弹起、Tab 图标 bounce，并改用 0.15–0.18s 的淡入，不把信息藏在运动里。

## 视觉系统

- **字体**：大标题与数字用 `.rounded` 设计，字距收紧（大标题 −1.25，小标号扩开 1.7）；正文用系统默认字体与中等字重。
- **色彩**：一种品牌玫瑰 `#DB6382`，只与蜜桃 / 淡紫做低饱和渐变；背景、卡片、浮层三级都是动态色，深色不是简单反色。
- **层级**：卡片圆角 22–30，卡片内边距 14–20，主按钮 999 胶囊，输入与的小选项 15–22；阴影仅在卡片抬起时出现，深色主要依靠描边和底色分层。
- **毛玻璃**：底部悬浮 Tab Bar 用 `.ultraThinMaterial` + 白色 0.22 描边 + 阴影，内容从下方滚过时自然透出来。
- **图标**：全部 SF Symbols，统一字重 `.semibold`、尺寸按层级；与系统 Dynamic Type、浅深色、无障碍标签一起工作。
- **原生优先**：外观用 `.segmented` picker，日期用系统 DatePicker，分享用 ShareLink，Sheet 用系统拖拽与 detents；不手搓会破坏系统辅助功能的假控件。
- **可读性**：任何可点元素都有 36–46pt 点击区，关键文字对比度用 dynamic `.primary` / `.secondaryLabel`，深色背景下的浅粉文字保持足够亮度。

## 快速核对

- [x] 按下反馈先于松手，不等待 `click`
- [x] 页面 / 标签 / 选择器都有出处与去向
- [x] 没有 `scale(0)` / 长 disembodied fade / 全屏 looping 装饰
- [x] 所有循环动画有 `accessibilityReduceMotion` 降级
- [x] 数字变化不导致整张卡片闪跳
- [x] Sheet 使用系统原生手势，不劫持滚动
- [x] 图标的 accessibilityLabel 与可见含义一致

> 待 Mac 上首次编译后的真机检查：用 2–5 倍慢速看主页入场与标签切换；用真实拇指试 Sheet 下拉中途反向；在设置开启「减弱动态效果」再跑一遍。代码层已配好降级，但手感最后一步必须在 iOS 18 真机上确认。
