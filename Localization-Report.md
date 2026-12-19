# 拾光 Lumi iOS — Localization Report (plain keys)

## Deliverables

| Language | File | Entries | Bytes | SHA-256 |
|---|---|---:|---:|---|
| Traditional Chinese (zh-Hant) | `D:\DeepSeek工作区\lumi-ios\Lumi\Localization\zh-Hant.lproj\Localizable.strings` | 561 | 45166 | `FFABE61A5C6707C5446082721BD6238DAAA201284B0D20C9AC8DB704DBF95D78` |
| English (en) | `D:\DeepSeek工作区\lumi-ios\Lumi\Localization\en.lproj\Localizable.strings` | 561 | 46799 | `138462044D065D91940A729D3A915A1E91357F92FD90BEB7A3E394DE057BF510` |

Both files are UTF-8 (no BOM), LF line endings, one `"key" = "value";` entry per line, sorted by the frequency order of the input. Keys are the exact Simplified Chinese source literal contents (no interpolation; none of these keys contains a backslash, quote, tab or newline).

## Coverage

- Input: 655 unique raw Swift string literals; 580 of them contain no `\(` interpolation.
- Translated: **561 / 580 = 96.72%** of all plain literals; both language files contain the same 561 keys.
- Skipped: **19 / 580 = 3.28%**, all non-UI (see below). No user-facing plain key was skipped.
- Direct UI copy: 550 keys → 550 / 550 = 100% (the 11 other translated keys are AI tool feedback JSON messages returned to the model, included so the assistant can reply consistently in the selected language: indices 26, 97–103, 104–106).
- Only plain literal keys were translated. `format-keys.en.strings` / `format-keys.zh-Hant.strings` were not created because interpolated keys are handled separately by the root agent.
- One raw entry in the input (`小组件`) is the final line; the apparent trailing newline in a naive split is an end-of-file artifact, not part of the key. Key `小组件` is translated as `小工具` / `Widgets`.

## Validation performed

- Parsed both files line by line with a strict regex: every non-comment line must be `"escaped-key" = "escaped-value";` (no raw newlines or unescaped quotes).
- Unescaped `\"`, `\\`, `\n`, `\t` and compared the resulting key set with the 580 plain strings extracted from the input: exactly 561 match, 19 are the documented skips, no duplicates, no unknown keys.
- Checked key sets and entry counts are identical in the two languages; no empty values.
- Verified whitespace-sensitive fragment keys/values keep leading/trailing spaces: `始于 ` / `Since `, ` 秒` / ` sec`, ` · 示例` / ` · Sample`, `，有备注` / `, with note`, `，已选中` / `, selected`, ` · 回到计时` / ` · Back to timer`, `本机时钟偏差 ` / `Clock offset `, ` · 更新失败，显示上次内容`, ` · 数据来自 60s API`.
- Verified no value contains a leftover `\(` interpolation substring and that placeholder tokens (`%@`, `%lld`, `%d`) and newline/tab escapes count zero in both key and value (none of the plain keys use them).
- Checked zh-Hant values for leftover Simplified-only characters with OpenCC's s2t character set; only shared glyphs (e.g. 注/面/系/台/里/才/吃/床) remain.
- Not runtime-tested (no iOS runtime on this Windows host); validation is static only.

## Skipped plain keys (19)

| # | Reason | Key |
|---:|---|---|
| 82 | Vision 分析文字，只附加到 AI 提示詞 | `照片解码失败，没有得到可用的本地描述。` |
| 83 | Vision 分析文字，只附加到 AI 提示詞 | `本地照片分析没有完成；用户只附上了照片，请根据文字或请用户简述画面。` |
| 84 | Vision 分析文字，只附加到 AI 提示詞 | `场景：没有识别出把握较高的标签` |
| 85 | Vision 分析文字，只附加到 AI 提示詞 | `场景标签（可能是近义类别）：` |
| 86 | Vision 分析文字，只附加到 AI 提示詞 | `照片中识别到的文字：` |
| 87 | LLM 工具定義（系統提示負載） | `在拾光里新建一个倒数日或纪念日。用户说『帮我记下 / 创建 / 加一个日子』时使用。日期用 YYYY-MM-DD，时间用 HH:MM；没有说时间就用当前时刻或 00:00。` |
| 88 | LLM 工具參數說明（系統提示負載） | `简洁的日子名称` |
| 89 | LLM 工具參數說明（系統提示負載） | `YYYY-MM-DD，本地日期` |
| 90 | LLM 工具參數說明（系統提示負載） | `HH:MM，本地时间` |
| 91 | LLM 工具參數說明（系統提示負載） | `是否为每年循环的倒数日，例如新年或生日` |
| 92 | LLM 工具定義（系統提示負載） | `修改已有倒数日或纪念日。优先从上下文里的 ID 使用 event_id；找不到 ID 时才用 or_title 匹配名称。只填需要修改的字段。` |
| 93 | LLM 工具定義（系統提示負載） | `把某个已存在的日子设为首页主卡；event_id 为空表示恢复自动挑选。` |
| 94 | LLM 工具定義（系統提示負載） | `修改首页今日纸条，最多 160 个字符；传空字符串清空。` |
| 95 | LLM 工具定義（系統提示負載） | `准确计算两个公历日期相隔的日历天数，计算日期差时优先使用本工具，不要心算。` |
| 96 | LLM 工具定義（系統提示負載） | `读取当前全部日子的结构化列表（ID、名称、类型、日期、备注）。` |
| 238 | 線上熱點負面詞過濾清單（不可改寫） | `杀戳血尸鬼死病穷哭泪悲哀愁恨苦战乱饥灾亡墓棺狱刑囚淫毒赌枪炮叹涕` |
| 470 | 送給模型的語言規則（非 UI） | `请使用简体中文回复。` |
| 471 | 送給模型的語言規則（非 UI） | `請使用繁體中文回覆。` |
| 497 | 線上熱點負面詞過濾清單（不可改寫） | `死因\|死亡\|去世\|离世\|遇害\|遇难\|身亡\|遗体\|尸体\|血案\|凶杀\|杀人\|枪击\|爆炸\|坠楼\|坠亡\|自杀\|轻生\|车祸\|地震\|海啸\|台风\|洪水\|山火\|疫情\|绝症\|重病\|癌症\|退婚\|离婚\|出轨\|家暴\|性侵\|猥亵\|强奸\|嫖娼\|毒品\|赌博\|判刑\|被捕\|落马\|双开\|战争\|导弹\|空袭\|袭击\|伤亡\|失踪\|遇险\|诈骗\|传销\|色情\|裸照\|虐童\|霸凌` |

No other plain key was skipped. Specifically, these user-visible families are fully covered: buttons/labels, alerts/toasts/errors, empty states, placeholders, accessibility labels, sample days, quotes (24), romantic ideas (24), encouragements (28), passcode flow, photo timeline/notes, widget guide, AI assistant UI, date calculator, milestones, event library and album.

## Integration notes

- The English values for word-order-dependent fragments were chosen to read naturally in their concatenation order: `还有` → `Only` (+ number + `days`), `已过` → `It's been`, `已经走过` → `Already`, `天开始` → `to go`, `把日子，过成` / `闪闪发光` / `的纪念。` → `Turn every day into` / `shining` / `memories.`. If the root agent later converts these to single format keys, those format strings should carry the full sentence instead.
- Unit keys were localized as compact units: `时/分/秒` → `h/m/s`, `分钟` → `min`, `轮` → `rounds`, `天` → `days`, `万/亿` → `ten thousand` / `hundred million`. (The current `hotCount` English branch already formats K/M separately and does not rely on these two values.)
- `照片` is the chat attachment label; it is translated `Photo`. `请使用简体中文回复。` and `請使用繁體中文回覆。` are system-prompt language rules and were intentionally skipped, as were the Vision-description fragments and the LLM tool definitions.
- Brand/product names kept as-is: `拾光 Lumi` (brand title key stays in both languages), `Lumi`, `DeepSeek`, `deepseek-chat`, `Key`, `API Key`, `Hitokoto`, `timeapi.io`, `60s API`, `Vision`, `Daniel`, `iPhone`, `iOS 18`, `Apple ID`, `App Group`, `Keychain`, `iCloud`.
- No Swift/source/docs files were modified and no git command was run; only the two `.lproj/Localizable.strings` files and this report were written.

