#!/usr/bin/env python3
"""Static regression checks for the Lumi 1.5 iPhone final source tree.

The Windows build machine cannot run SwiftUI or XCTest. This script guards the
source-level contracts that are easy to regress while the Xcode cloud runner
does the real compiler pass.
"""

from __future__ import annotations

import pathlib
import re
import sys


ROOT = pathlib.Path(__file__).resolve().parent.parent
APP = ROOT / "Lumi"
WIDGETS = ROOT / "LumiWidgets"
SHARED = ROOT / "LumiShared"
errors: list[str] = []
checks = 0


def check(condition: bool, name: str) -> None:
    global checks
    checks += 1
    if not condition:
        errors.append(name)
        print("FAIL " + name)
    else:
        print("ok   " + name)


def read_tree(directory: pathlib.Path) -> str:
    return "\n".join(path.read_text(encoding="utf-8") for path in sorted(directory.rglob("*.swift")))


def swift_unescape(raw: str) -> str:
    return (
        raw.replace("\\n", "\n")
        .replace("\\t", "\t")
        .replace('\\"', '"')
        .replace("\\\\", "\\")
    )


def parse_strings(path: pathlib.Path) -> dict[str, str]:
    if not path.exists():
        return {}
    text = path.read_text(encoding="utf-8-sig")
    result: dict[str, str] = {}
    pattern = re.compile(r'"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;', re.S)
    for key, value in pattern.findall(text):
        normalized = (
            key.replace("\\n", "\n")
            .replace("\\t", "\t")
            .replace('\\"', '"')
            .replace("\\\\", "\\")
        )
        result[normalized] = value
    return result


all_swift = read_tree(APP)
widget_swift = read_tree(WIDGETS) + "\n" + read_tree(SHARED)
check("struct LumiCountdownWidget" in widget_swift, "countdown widget exists")
check("struct LumiDaysWidget" in widget_swift, "multi-day widget exists")
check("struct LumiFocusWidget" in widget_swift, "focus widget exists")
check("LumiCountdownConfiguration" in widget_swift, "countdown widget is configurable")
check("LumiDaysConfiguration" in widget_swift, "multi-day widget is configurable")
check(widget_swift.count("StaticConfiguration(kind: kind, provider: Lumi") >= 3 and "StaticConfiguration(kind: kind, provider: LumiCountdownStaticProvider())" in widget_swift and "StaticConfiguration(kind: kind, provider: LumiDaysStaticProvider())" in widget_swift and "StaticConfiguration(kind: kind, provider: LumiFocusStaticProvider())" in widget_swift and widget_swift.count("AppIntentConfiguration(kind: kind, intent: LumiCountdownConfiguration.self, provider: LumiCountdownProvider())") == 1 and widget_swift.count("AppIntentConfiguration(kind: kind, intent: LumiDaysConfiguration.self, provider: LumiDaysProvider())") == 1, "static widgets stay registered and the AppIntent definitions remain available for signed builds")
check('let kind: String = "LumiCountdownWidgetEditable"' in widget_swift and 'let kind: String = "LumiDaysWidgetEditable"' in widget_swift and "LumiCountdownEditableWidget()" not in widget_swift and "LumiDaysEditableWidget()" not in widget_swift and "LumiCountdownSlotWidget(slot: 2)" in widget_swift and "LumiCountdownSlotWidget(slot: 3)" in widget_swift and "LumiCountdownSlotWidget(slot: 4)" in widget_swift and "LumiCountdownSlotWidget(slot: 5)" in widget_swift and "LumiCountdownWidgetSlot" in widget_swift and "makeSlotEntry(eventID:" in widget_swift and "snapshot.slotEventIDs?[String(slot)]" in widget_swift and "var widgetSlotEventIDs: [String: UUID]? = nil" in all_swift and "var slotEventIDs: [String: String]?" in widget_swift and "slotEventIDs: slotEventIDs" in all_swift, "signature-independent static slots 2-5 are registered and read their own in-app day; the broken AppIntent descriptors are no longer in the bundle")
check('let kind: String = "LumiCountdownWidget"' in widget_swift and 'let kind: String = "LumiDaysWidget"' in widget_swift and 'let kind: String = "LumiFocusWidget"' in widget_swift and "StaticV2" not in widget_swift, "widgets keep the original kind names so already-placed widgets bind to the descriptor and do not turn white")
check("LumiWidgetStore: appGroup=%d keychain=%d pasteboard=%d shared=%d groups=%ld keychainGroups=%ld" in widget_swift, "widget snapshot transport diagnostics log which transport is readable")
check("signedEntitlementArray(\"com.apple.security.application-groups\")" in widget_swift and "private static let availableAppGroups: [String]" in widget_swift and "for group in availableAppGroups" in widget_swift and "signedEntitlementArray(\"keychain-access-groups\")" in widget_swift and "sharedKeychainGroupCandidates" in widget_swift and "forResource: \"embedded\", withExtension: \"mobileprovision\"" in widget_swift, "widget sharing discovers the actual signed app-group / keychain-access-group entitlements from the signed profile instead of assuming the paid team's group")
check("LumiWidgetEntityQuery" in widget_swift, "widget day picker query exists")
check("LumiWidgetStore.save" in all_swift and "LumiWidgetStore.load" in widget_swift, "App Group snapshot round-trip exists")
check("LumiFocusLiveActivity" in widget_swift and "DynamicIsland" in widget_swift, "Live Activity and Dynamic Island retained")
check("LumiLiveActivity: request failed" in all_swift and "LumiLiveActivity: requested id" in all_swift and "LumiLiveActivity: activities disabled" in all_swift and "func refreshWidgets() {\n        syncWidgetSnapshot()\n        syncLiveActivity()" in all_swift and "syncLiveActivity()\n        if languageWasUnset" in all_swift, "Live Activity request failures are logged and an existing running/paused session is re-published on launch and foreground")
check(widget_swift.count("Daniel") >= 5 and "Daniel" in all_swift, "Daniel credit appears in widgets and app")
check("widgetEventIDs" in all_swift and "widgetFeaturedEventID" in all_swift and "var pinnedEventIDs" in widget_swift and "var defaultEventID" in widget_swift, "widget selections persist in app state and in the shared snapshot")
check("var preferredEvents" in widget_swift and "snapshot.preferredEvents" in widget_swift and "if let defaultEventID, let picked = allEvents.first(where: { $0.id == defaultEventID })" in widget_swift, "widget providers honor in-app default days and the default single day")
check("struct WidgetSelectionView" in all_swift and "选择小组件显示的日子" in all_swift and "在 App 里选择小组件显示的日子" in all_swift and "恢复自动选择" in all_swift, "in-app widget day selection screen is reachable from settings and guide")
check(
    widget_swift.count(".widgetURL(LumiDeepLink.widgetPickerURL)") >= 2
    and "enum LumiDeepLink" in read_tree(SHARED)
    and "static let widgetPickerURLString = \"lumi://widget-pick\"" in read_tree(SHARED)
    and "url.host?.lowercased() == widgetPickerHost" in read_tree(SHARED)
    and "CFBundleURLSchemes" in (APP / "Info.plist").read_text(encoding="utf-8")
    and "<string>lumi</string>" in (APP / "Info.plist").read_text(encoding="utf-8")
    and ".onOpenURL" in (APP / "RootView.swift").read_text(encoding="utf-8")
    and "handleWidgetPickerLink(url)" in (APP / "RootView.swift").read_text(encoding="utf-8")
    and "pendingWidgetPicker = true" in (APP / "RootView.swift").read_text(encoding="utf-8")
    and "presentWidgetPickerIfPossible()" in (APP / "RootView.swift").read_text(encoding="utf-8")
    and "guard pendingWidgetPicker, !store.isLocked, !showSplash else { return }" in (APP / "RootView.swift").read_text(encoding="utf-8")
    and "WidgetSelectionView()" in (APP / "RootView.swift").read_text(encoding="utf-8"),
    "tapping That Day or Days List opens the in-app picker through one shared URL route; the request waits through splash, passcode and an open Settings sheet instead of being dropped",
)
check(
    "var changeDay: String { pick(\"换日子\", \"換日子\", \"Change day\") }" in widget_swift
    and widget_swift.count("showsChangeDay: true") >= 2
    and widget_swift.count("entry.strings.changeDay") >= 3
    and "Text(strings.changeDay)" in widget_swift
    and "轻点组件右上角「换日子」即可选择" in widget_swift
    and "上一版带「可编辑」字样的 AppIntent 组件在「全能签」等签名下可能选完变空白" in all_swift
    and "4.7 已把它们从组件画廊移除" in all_swift
    and "多块『那一天』" in all_swift
    and "长按菜单里不会出现「编辑小组件」" not in all_swift
    and "拾光 · 那一天 · 第 2 块" in all_swift,
    "widgets keep the Change day tap path and the guide explains static per-slot fallback after editable AppIntents turned blank",
)
check("        startClock()\n        rescheduleEventNotifications()\n        // Always refresh" in all_swift, "widget snapshot is refreshed at app launch")

check("photoNotes" in all_swift and "struct LumiPhotoNote" in all_swift, "private photo note model exists")
check("struct PhotoTimelineView" in all_swift, "system photo timeline view exists")
check("case today, days, timeline, tools, focus" in all_swift, "bottom navigation has Today, merged Days, Timeline, Tools and Focus tabs")
check("struct DaysView" in all_swift and "LumiDaysSegment" in all_swift, "Countdowns and Anniversaries are merged behind one Days tab")
check("case .timeline:" in all_swift and "PhotoTimelineView(asTab: true)" in all_swift, "Timeline is a first-class bottom tab")
check("case .tools:" in all_swift and "ToolsTabView()" in all_swift, "Tools is a first-class bottom tab")
check("struct ToolsListView" in all_swift and "ToolsTabView" in all_swift, "Tools tab reuses the full Tools list")
check("struct TimelinePhotoCard" in all_swift and "noteText: summary?.text" in all_swift, "timeline photo cards show note text previews")
check("TimelineFilter.timelineOptions" in all_swift and "TimelineFilter.timelineOptions.contains(filter)" in all_swift and "case .noted" in all_swift, "timeline can filter photos, videos and annotated media")
check("photoDiaryNotes(for" in all_swift and "diaryNotesSection" in all_swift, "timeline detail also shows diary notes attached to the photo")
check('Text(dateText)' in all_swift and "dateFormatter.dateStyle = .medium" in all_swift and "dateFormatter.timeStyle = .short" in all_swift, "timeline cards show capture date and time")
check("NSCache<NSString, UIImage>" in all_swift and "totalCostLimit" in all_swift, "timeline image cache is memory bounded")
check("if cache.count > 180" not in all_swift, "unbounded photo dictionary cache is gone")
check("startCachingTimelineThumbnails" in all_swift and "stopCachingTimelineThumbnails" in all_swift, "timeline prefetches and releases PhotoKit thumbnails")
check("noteVisible" in all_swift and "range.upperBound - index > 10" in all_swift, "timeline prefetch window follows visible cells")
check("LumiTimelineBuilder.make" in all_swift and "diaryByAsset" in all_swift and "model.rebuild(from: newState)" in all_swift, "timeline notes are indexed once per data change instead of per card")
check("targetSize: CGSize(width: 3000, height: 3000)" in all_swift and "PHImageManagerMaximumSize" not in all_swift, "photo detail decode is bounded for zoom")
check("enum TimelineViewMode" in all_swift and "TimelineModeSwitch(mode: $viewMode)" in all_swift and "TimelineCalendarBoard(" in all_swift, "timeline can switch to a month calendar")
check("TimelineCalendarDayDetailView" in all_swift and "selectedCalendarDay" in all_swift and "TimelineCalendarLogic.dayData" in all_swift, "calendar selects a day and opens its records")
check("TimelineFilter.calendarOptions" in all_swift and "case .events" in all_swift and "case .diary" in all_swift and "case .focus" in all_swift, "calendar filters days, diary, photos, videos, notes and focus")
check("PHAssetMediaType.video.rawValue" in all_swift and "TimelineVideoPlayerView" in all_swift and "requestAVAsset(forVideo:" in all_swift and "import AVKit" in all_swift, "timeline includes videos and has PhotoKit video playback")
check("matching: .any(of: [.images, .videos])" in all_swift and "pendingAssetID == nil" in all_swift, "diary media picker accepts photos and videos")
check("mediaDays" in all_swift and "diaryDays" in all_swift and "photoMonths" in all_swift and "videoMonths" in all_swift, "calendar day indexes are precomputed on the snapshot")
check("final class LumiScrollMemory" in all_swift and "onScrollGeometryChange" in all_swift and "scrollPosition($position)" in all_swift and "position.scrollTo(y: saved)" in all_swift, "per-tab scroll positions are saved and restored with ScrollPosition")
for _scroll_key in ["today", "focus", "days.countdowns", "days.anniversaries"]:
    check('lumiScrollMemory("' + _scroll_key + '"' in all_swift, "scroll memory wired to tab or segment: " + _scroll_key)
check('asTab ? "timeline" : nil, ready: didLoadTimeline' in all_swift, "timeline restores only after its async library load")
check('scrollKey: "tools"' in all_swift and ".lumiScrollMemory(scrollKey)" in all_swift, "tools tab passes its scroll key only when it is a tab")
check("LumiScrollMemory()" in all_swift and ".environmentObject(scrollMemory)" in all_swift and "scrollMemory.persistNow()" in all_swift, "scroll memory lives above tab views and persists on background")
check("rednoteSources" in all_swift and "60s.mizhoubaobei.top/v2/rednote" in all_swift and "60s.viki.moe/v2/rednote" in all_swift and "60s-api.viki.moe/v2/rednote" in all_swift, "rednote hot feed falls back through public 60s instances")
check("let sources = feed == .weibo ? hotSources : rednoteSources" in all_swift and "for source in sources" in all_swift, "hot feed tries every source until one succeeds")
check('let cacheBusted = feed == .weibo ? "?_=\\(stamp)" : ""' in all_swift and 'URL(string: source + cacheBusted)' in all_swift, "rednote mirror is called without its unsupported cache-buster query")
check("let requestFeed = state.settings.hotFeed ?? .weibo" in all_swift and "(state.settings.hotFeed ?? .weibo) != requestFeed" in all_swift and "await refreshHot(manual: manual)" in all_swift, "hot feed ignores a stale response after switching between weibo and rednote")
check("ZoomablePhotoScrollView" in all_swift and "maximumZoomScale = 6" in all_swift and "viewForZooming" in all_swift, "full-screen photo viewer has pinch zoom and panning")
check("UITapGestureRecognizer" in all_swift and "handleDoubleTap" in all_swift and "zoom(to:" in all_swift, "full-screen photo viewer double-tap zooms toward the tapped point")
check("viewerItem = PhotoViewerItem(image: image)" in all_swift and "FullScreenPhotoViewer(image: item.image)" in all_swift, "photo detail opens the zoomable full-screen viewer")
check("class ZoomingImageScrollView: UIScrollView" in all_swift and "override func layoutSubviews()" in all_swift and "scrollView.onLayout =" in all_swift and "coordinator.layoutIfNeeded(scrollView)" in all_swift, "zoom layout is configured from UIKit layoutSubviews after real bounds arrive")
check("let content = imageView?.frame.size ?? scrollView.contentSize" in all_swift, "zoom centering uses the zoom view's current frame")
check("PHAsset.fetchAssets" in all_swift and "requestImage" in all_swift, "timeline reads PHAsset library")
check("await LumiPhotoLibrary.requestImage(for: assetID" in (APP / "PlanViews.swift").read_text(encoding="utf-8"), "new diary photo entries reference Photos assets asynchronously")
check("LumiPhotoStore.save" not in (APP / "PlanViews.swift").read_text(encoding="utf-8"), "new diary flow does not copy a second photo")
check("LumiPhotoNote" in all_swift and "photoNotes = notes" in all_swift, "notes persist in AppState")
check("import LocalAuthentication" in all_swift and "NSFaceIDUsageDescription" in (APP / "Info.plist").read_text(encoding="utf-8"), "Face ID framework and privacy usage text are present")
check("faceIDEnabled" in all_swift and "unlockWithFaceID" in all_swift and "LumiBiometric" in all_swift, "Face ID can unlock after passcode is enabled")
check("LumiToolbarAction" in all_swift and "accentSolid" in all_swift and "accentWarmSolid" in all_swift, "shared toolbar button palette and contrast-safe accent fills exist")
check("case mint, sky, lemon, sakura, lavender, coral" in all_swift, "day palette has more soft color choices")
check("customColorHex" in all_swift and "自定义日子颜色" in all_swift and "LumiColor.allCases" in all_swift, "each day can pick a custom color with ColorPicker")
check("matchedGeometryEffect(id: \"days-segment-pill\"" in all_swift and "Capsule().fill(LumiTheme.raised.opacity(0.82))" in all_swift, "Days segment is a rounded sliding capsule")
check("OnlineService.syncTime" in all_swift and "f.m.suning.com" in all_swift and "cdn-cgi/trace" in all_swift and "waitsForConnectivity = false" in all_swift, "fast parallel multi-source time check exists")
check("timeapi.io" not in all_swift and "timeBase" not in all_swift, "slow single timezone API is no longer used")

check("enum LumiPasscodeStore" in all_swift and "SHA256.hash" in all_swift, "passcode uses salted hash")
check("SecItemAdd" in all_swift and "SecItemCopyMatching" in all_swift, "passcode digest is stored in Keychain")
check("struct PasscodeLockView" in all_swift and "fullScreenCover" in all_swift, "passcode lock gate exists")
check("case sixDigits" in all_swift and "case custom" in all_swift, "six-digit and custom passcode modes exist")
check("lockIfNeeded" in all_swift, "app locks after background")

check("aiToolDefinitions" in all_swift and "performAIToolCall" in all_swift, "AI tool definitions and executor exist")
for tool in ["create_event", "update_event", "delete_event", "add_diary_entry", "update_diary_entry", "delete_diary_entry", "set_photo_note", "delete_photo_note", "control_timer", "update_settings", "set_focus_stat", "delete_focus_stat", "reset_all_data"]:
    check('"' + tool + '"' in all_swift, "AI tool exists: " + tool)
check('"tool_calls"' in all_swift and '"tool_choice"' in all_swift, "DeepSeek function-calling loop exists")
check("runAIToolCall(name: name, argumentsJSON: arguments)" in all_swift and "requestAIPendingApproval" in all_swift and "resolveAIPendingApproval" in all_swift, "every mutating AI tool waits for explicit user approval")
check("AIApprovalCard" in all_swift and "只有点了确认，小光才会真正修改你的数据。" in all_swift, "the chat shows a local approval card before writing")
check("deleteAIMessage" in all_swift and "clearAIHistory" in all_swift and "UIPasteboard.general.string = message.text" in all_swift, "chat messages can be copied, deleted individually, or cleared")
check(".frame(width: 70, height: 28)" not in all_swift and "Text(\"切换主卡\")" in all_swift, "hero switch button no longer truncates its label")
check("LumiSpeechRecognizer" in all_swift and "SFSpeechRecognizer" in all_swift, "voice input exists")
check("attachmentImage" in all_swift and "PhotosPicker" in all_swift, "AI accepts a photo attachment")
check("VNClassifyImageRequest" in all_swift and "VNRecognizeTextRequest" in all_swift, "photo is analyzed locally")
check("NSSpeechRecognitionUsageDescription" in (APP / "Info.plist").read_text(encoding="utf-8"), "speech permission text is declared")
check("NSMicrophoneUsageDescription" in (APP / "Info.plist").read_text(encoding="utf-8"), "microphone permission text is declared")

check("TimelineView(.animation" in all_swift, "clock uses display-linked TimelineView")
check("Canvas {" in all_swift and "strokeHand" in all_swift, "analog clock is drawn smoothly")
check("isSettingsPresented" in all_swift and "setSettingsPresented" in all_swift, "settings freezes background clock publications")
check("paused: !tabActive || clock.isCovered" in all_swift and "var isSettingsPresented: Bool { clock.isCovered }" in all_swift and "@Published var isSettingsPresented" not in all_swift, "clock animation pauses behind Settings via the isolated clock's covered flag")
check("startHotLoadIfNeeded" in all_swift and "guard !isSettingsPresented" in all_swift, "hot refresh does not churn Settings")

check("case zhHans" in all_swift and "case zhHant" in all_swift and "case en" in all_swift, "three language choices are modeled")
check("LumiLocalization.current" in all_swift, "code-driven strings use selected language")
check("store.language.localeIdentifier" in all_swift, "root environment locale follows selected language")
check("LumiSettings" in all_swift and "var language: LumiLanguage?" in all_swift, "language settings are backward-compatible")

plist = (APP / "Info.plist").read_text(encoding="utf-8")
project = (ROOT / "project.yml").read_text(encoding="utf-8")
widget_plist = (WIDGETS / "Info.plist").read_text(encoding="utf-8")
check("<string>4.14</string>" in plist and "<string>89</string>" in plist, "app Info.plist version/build is final")
check('MARKETING_VERSION: "4.14"' in project and 'CURRENT_PROJECT_VERSION: "89"' in project, "project.yml version/build is final")
check("<string>4.14</string>" in widget_plist and "<string>89</string>" in widget_plist, "widget version/build matches app")
check("v1.4.1" not in all_swift, "stale 1.4.1 label removed")
check("v4.14" in all_swift, "about page displays final version")
check("NSPhotoLibraryUsageDescription" in plist, "photo library permission text is declared")

en_strings = parse_strings(APP / "Localization" / "en.lproj" / "Localizable.strings")
zh_hant_strings = parse_strings(APP / "Localization" / "zh-Hant.lproj" / "Localizable.strings")
check(len(en_strings) >= 500, "English localization has substantial coverage")
check(len(zh_hant_strings) >= 500, "Traditional Chinese localization has substantial coverage")

literal_keys = set()
format_keys = set()
for match in re.finditer(r'L10n(Format)?\("((?:[^"\\]|\\.)*)"', all_swift):
    key = swift_unescape(match.group(2))
    if match.group(1):
        format_keys.add(key)
    else:
        literal_keys.add(key)

missing_en = sorted(k for k in literal_keys if k not in en_strings)
missing_hant = sorted(k for k in literal_keys if k not in zh_hant_strings)
check(not missing_en, "every L10n literal key is translated to English" + (": " + repr(missing_en[:8]) if missing_en else ""))
check(not missing_hant, "every L10n literal key is translated to Traditional Chinese" + (": " + repr(missing_hant[:8]) if missing_hant else ""))

missing_format_en = sorted(k for k in format_keys if k not in en_strings)
missing_format_hant = sorted(k for k in format_keys if k not in zh_hant_strings)
check(not missing_format_en, "every L10nFormat key is translated to English" + (": " + repr(missing_format_en[:8]) if missing_format_en else ""))
check(not missing_format_hant, "every L10nFormat key is translated to Traditional Chinese" + (": " + repr(missing_format_hant[:8]) if missing_format_hant else ""))
for key in sorted(format_keys):
    if key in en_strings:
        check(en_strings[key].count("%") >= key.count("%") - key.count("%%"), "format specifiers preserved: " + key)

# SwiftUI literal string keys should be covered too. Interpolated literals are
# excluded because SwiftUI synthesizes their format specifiers at compile time.
ui_literal_keys = set()
for match in re.finditer(
    r'(?:Text|Label|Button|TextField|SecureField|Toggle|ProgressView|Picker|navigationTitle|alert)\(\s*"((?:[^"\\\n]|\\.)*)"',
    all_swift,
):
    raw = match.group(1)
    if "\\(" in raw:
        continue
    value = swift_unescape(raw)
    if re.search(r"[\u4e00-\u9fff]", value):
        ui_literal_keys.add(value)
ui_missing_en = sorted(k for k in ui_literal_keys if k not in en_strings)
ui_missing_hant = sorted(k for k in ui_literal_keys if k not in zh_hant_strings)
check(not ui_missing_en, "every plain SwiftUI literal key has an English entry" + (": " + repr(ui_missing_en[:8]) if ui_missing_en else ""))
check(not ui_missing_hant, "every plain SwiftUI literal key has a Traditional Chinese entry" + (": " + repr(ui_missing_hant[:8]) if ui_missing_hant else ""))

today_source = (APP / "TodayView.swift").read_text(encoding="utf-8")
home = today_source.split("LazyVStack(alignment: .leading, spacing: 16) {", 1)[1].split("private var greeting", 1)[0]
def home_pos(token: str) -> int:
    return home.find(token)
check(
    home_pos("TodayGreeting()") >= 0
    and home_pos("TodayGreeting()") < home_pos("NowCard()") < home_pos("featuredHero") < home_pos("quickLinks") < home_pos("CheerBanner()"),
    "Today home order is greeting -> clock -> featured anniversary -> secondary content",
)
check("private var clockBackdrop" in today_source and "LumiTheme.font(size: 52" in today_source and "AnalogClock(date: date, paused: !tabActive || clock.isCovered, size: 88)" in today_source, "NowCard uses larger digital time and an 88pt analog dial with a tinted backdrop")
check("var size: CGFloat = 64" in today_source and ".frame(width: size, height: size)" in today_source, "AnalogClock accepts its rendered size")
hero_block = today_source.split("private var heroBackdrop", 1)[1].split("private var eyebrow", 1)[0]
check("SunOrb(" not in hero_block and "Circle().stroke" not in hero_block and "LinearGradient(" in hero_block, "featured HeroCard keeps only a calm gradient backdrop")
check('quickLink(title: "更多小工具"' in today_source and 'quickLink(title: "照片时间轴"' in today_source and "private func quickLink" in today_source and "minHeight: 56" in today_source, "home shortcuts are compact 56pt two-up quick links below the hero")
check('Text("把日子，过成")' not in today_source and "Text(LumiLogic.greeting(date))" in today_source and "private struct TodayGreeting: View" in today_source, "home greeting is compact and lives in its own isolated leaf")

store_source = (APP / "Store.swift").read_text(encoding="utf-8")
check("@Published var now" not in store_source and "let clock = LumiClock()" in store_source and "var now: Date { clock.now }" in store_source, "LumiStore no longer publishes a per-second date to every observer")
check("        clock.now = current" in store_source and ".environmentObject(store.clock)" in all_swift, "only the isolated LumiClock ticks once per second and it is injected into the environment")
clock_observer_count = all_swift.count("@EnvironmentObject private var clock: LumiClock")
check(clock_observer_count == 7, f"only seven time-dependent leaves subscribe to LumiClock (found {clock_observer_count})")
check("private struct TodayGreeting: View" in today_source and "TodayGreeting()" in today_source and "TimelineView(.periodic(from: .now, by: 60))" in today_source and "@EnvironmentObject private var clock: LumiClock" not in today_source[today_source.find("private struct TodayGreeting: View"):today_source.find("// MARK: - Current time")], "Today greeting is isolated in a minute-cadence timeline leaf, not the per-second clock")
check("private struct TopBarTimerBadge: View" in all_swift and "TimelineView(.periodic(from: .now, by: 16))" in today_source, "TopBar does not subscribe to LumiClock; only its tiny timer badge and the 16-second encouragement timeline do")
check("guard value != cachedAccentHex else { return }" in all_swift and "guard choice != cachedFontChoice else { return }" in all_swift, "unchanged theme values no longer rebuild palettes or write preferences on every state mutation")
check("private var moment: Moment { LumiLogic.moment(for: event, at: clock.now) }" in all_swift and "moment: LumiLogic.moment(for: event, at: store.now)" not in all_swift, "HeroCard and EventCardView compute their moment from the isolated clock")
check("store.clockNow" not in all_swift, "no view reads the old store-wide live clock")
plan_source = (APP / "PlanViews.swift").read_text(encoding="utf-8")
check(plan_source.count('.lumiScrollMemory("days.countdowns")') == 1 and plan_source.count('.lumiScrollMemory("days.anniversaries")') == 1, "countdown and anniversary each own exactly one distinct scroll-memory key")

settings_source = (APP / "SettingsSheet.swift").read_text(encoding="utf-8")
theme_source = (APP / "Theme.swift").read_text(encoding="utf-8")
check("ShareLink(" not in settings_source and settings_source.count("store.backupExportSnapshot()") == 1 and "LumiStore.exportFileURL(state: snapshot.state, ai: snapshot.ai)" in settings_source and "@State private var exportShare" in settings_source and "LumiExportActivityView" in settings_source and "UIActivityViewController" in settings_source, "settings export is created only when tapped, and the multi-megabyte encode / photo reads / writes run off the main actor")
check("nonisolated static func exportFileURL(state: AppState, ai: LumiBackupAISidecar) -> URL?" in all_swift and "func backupExportSnapshot() -> (state: AppState, ai: LumiBackupAISidecar)" in all_swift and "isExporting ? L10n(\"正在生成备份…\")" in settings_source and "正在生成备份…" in all_swift, "export shows a generating spinner, keeps the main thread free, then presents the share sheet")
check("encoder.outputFormatting = [.prettyPrinted, .sortedKeys]" not in store_source, "temporary backup JSON uses compact encoding")
check("top?.view.layoutIfNeeded()" not in theme_source and "func setStyle(" in theme_source and "top.overrideUserInterfaceStyle != style" in theme_source, "settings interface-style bridge does not force full layout on every SwiftUI update")
check("ForEach(Section.allCases" in settings_source and "sectionView(section)" in settings_source and "case .about: aboutCard" in settings_source, "settings cards are built through ForEach so LazyVStack can defer offscreen card bodies")

# --- Lumi 1.5.21: stability, feature and AI invariants -----------------------

check("setCategory(.playback, mode: .moviePlayback" in all_swift and "nextPlayer.isMuted = false" in all_swift and "nextPlayer.volume = 1" in all_swift, "video playback explicitly uses the movie audio session with sound enabled")
check("visitedTabs" in all_swift and "ForEach(LumiTab.allCases)" in all_swift and ".opacity(store.tab == tab ? 1 : 0)" in all_swift and "@StateObject private var inactiveClock = LumiClock()" in all_swift, "visited tabs stay alive behind an opacity switch")
check(".environment(\.lumiTabActive, store.tab == tab && !showSplash)" in all_swift and ".environmentObject(store.tab == tab ? store.clock : inactiveClock)" in all_swift, "cached tabs receive activity and splash-time animation gating")
check("private func scheduleSave()" in all_swift and "pendingSaveTask" in all_swift and "Task.sleep(nanoseconds: 180_000_000)" in all_swift and "func flushPendingSave()" in all_swift, "state and widget writes are coalesced after a burst")
check("store.flushPendingSave()" in all_swift and "store.refreshWidgets()" in all_swift, "pending saves and widget snapshots flush on foreground changes")
check("@Published var isSettingsPresented" not in all_swift and "var isSettingsPresented: Bool { clock.isCovered }" in all_swift and "@Published var isCovered = false" in all_swift, "settings presentation no longer invalidates the whole store")
check("guard persistTask == nil else { return }" in all_swift and ".opacity(restoring ? 0 : 1)" in all_swift and "try? await Task.sleep(nanoseconds: 40_000_000)" in all_swift, "scroll memory avoids per-frame tasks and hides the restore jump")
check("struct LumiStoredImage<Content: View>: View" in all_swift and "LumiPhotoLibrary.requestImage(for: assetID, targetSize: targetSize)" in all_swift and "Task.detached(priority: .utility)" in all_swift, "diary thumbnails load asynchronously after layout")
check("LumiPhotoLibrary.image(for: assetID" not in all_swift and "await LumiPhotoLibrary.requestImage(for: assetID, targetSize: CGSize(width: 900, height: 900))" in all_swift, "picking a diary photo no longer blocks the main thread with a synchronous Photos read")
check("private static func rebuildAccentCache()" in all_swift and "static var accentSolid: Color { cachedAccentSolidColor }" in all_swift and "private static var cachedCalendar = makeCalendar()" in all_swift, "accent colors and the Gregorian calendar are cached")
check("guard oldState.events != newState.events" in all_swift and "guard tabActive else { return }" in all_swift and ".onChange(of: tabActive)" in all_swift, "the photo timeline ignores unrelated or hidden-tab state changes")
check("enum LumiAIEngine" in all_swift and "var engine: LumiAIEngine? = nil" in all_swift and "case local" in all_swift, "AI messages record their local or DeepSeek source")
check("enum LumiLocalAssistant" in all_swift and "func sendLocalAssistantMessage(_ raw: String" in all_swift and "aiMode == .local" in all_swift and "let reply = LumiLocalAssistant.respond(" in all_swift, "a deterministic on-device assistant runs with no key and no network")
check("if showKeyEditor {" in all_swift and "@Published var aiMode: LumiAIEngine = .local" in all_swift and "LumiAIEngine.local, .deepSeek" in all_swift and "modeBar" in all_swift, "AI chat is reachable without a key and has a mode switch")
check("struct LumiTodo" in all_swift and "var todos: [LumiTodo]? = nil" in all_swift and "func addTodo(" in all_swift and "func setTodoCompleted(" in all_swift and "func deleteTodo(" in all_swift, "to-dos have a backward-compatible model and CRUD operations")
check("struct TodoSummaryCard" in all_swift and "struct TodoListView" in all_swift and "struct TodoEditorSheet" in all_swift and "TodoSummaryCard(onOpen:" in all_swift and 'row("待办事项"' in all_swift, "to-dos are visible on Today and reachable from Tools")
check("duePreset" in all_swift and "TodoDuePreset" in all_swift and ".labelStyle(.titleAndIcon)" in all_swift, "to-dos include quick date presets")
check('"list_todos"' in all_swift and '"create_todo"' in all_swift and '"update_todo"' in all_swift and '"set_todo_completed"' in all_swift and '"delete_todo"' in all_swift, "AI exposes read and confirmed-write to-do tools")
check("case \"create_todo\": return aiCreateTodo(args)" in all_swift and "case \"delete_todo\": return aiDeleteTodo(args)" in all_swift and "func aiResolveTodo(" in all_swift, "AI to-do tools are routed through the approval gate")
check("case \"create_todo\":" in (APP / "LumiAIApproval.swift").read_text(encoding="utf-8") and "case \"set_todo_completed\":" in (APP / "LumiAIApproval.swift").read_text(encoding="utf-8") and "todos.count) 件待办" in all_swift, "AI to-do mutations have specific confirmation cards and reset copy")
check("todoLines" in all_swift and "settingsLine" in all_swift and "widgetSummary" in all_swift and '"todo_count": todos.count' in all_swift and '"hot_items":' in all_swift, "AI context covers to-dos, settings, hot items and widget choices")
check("【拾光 Lumi 使用手册】" in all_swift and "【工具使用】" in all_swift and "不要编造不存在的按钮、页面或功能" in all_swift, "DeepSeek prompt is tuned with the real app structure and tool rules")
check("已加入" in all_swift and "templateID" in all_swift and "func existingEvent(for template" in all_swift and "event.templateID = template.id" in all_swift, "Event Library marks added templates and avoids duplicate additions")
check('id: "exam"' in all_swift and 'id: "new-year"' in all_swift and 'id: "together"' in all_swift and 'id: "new-skill"' in all_swift and "visibleTemplates" in all_swift and "libraryChip(title:" in all_swift, "Event Library has richer, filterable templates")
check("private var lockEmblem" in all_swift and "private var errorSlot" in all_swift and "只属于这台 iPhone" in all_swift and "输入 6 位密码，回到你的拾光。" in all_swift, "the passcode lock has a finished Apple-style lock screen")
check("static let editorials: [String]" in all_swift and "static func editorial(at date: Date" in all_swift and "struct LumiEditorialBanner" in all_swift and "LumiEditorialBanner(shift:" in all_swift, "the Xiaohongshu feed has a curated editorial encouragement card")
check("func setDuration(_ kind: DurationAdjustment, to value: Int)" in all_swift and "durationPresets(for:" in all_swift and "return [15, 25, 45, 60, 90, 120]" in all_swift and "store.setDuration(kind, to: choice)" in all_swift, "Focus durations have one-tap long presets")
check("var startDate: Date? = nil" in widget_swift and "func elapsedDays(at date: Date) -> Int?" in widget_swift and "anniversaryDays" in widget_swift and "startDate: event.date" in all_swift, "widget anniversary days use the saved start date instead of next-anniversary countdown")
check("private var isElapsedAnniversary: Bool" in all_swift and "case .anniversary: return L10n(\"已经\")" in all_swift and "isElapsedAnniversary ? moment.elapsedDays : moment.days" in all_swift and "return L10n(\"一起走过的日子\")" in all_swift, "the Today hero and list show elapsed days for anniversaries while keeping the next anniversary as secondary copy")
check("return elapsed >= 0 ? elapsed : nil" in widget_swift and "daysToNextAnniversary(at date: Date)" in widget_swift and "已经走过 \\(elapsed) 天" in widget_swift, "widget anniversary numbers use elapsed calendar days and a real next-anniversary count")
check("if event.kind == .countdown && moment.state == .passed { return nil }" not in (APP / "Store.swift").read_text(encoding="utf-8"), "widget snapshot keeps passed countdowns so a pinned widget never loses its event")
check("defaults.synchronize()" in widget_swift and "static var isSharedContainerAvailable: Bool" in widget_swift and "func refreshWidgets()" in all_swift and "widgetSyncStatus" in all_swift, "widget writes are flushed and the app reports the real shared-container status")
check("private static func bridgePasteboard" in widget_swift and "board.setPersistent(true)" in widget_swift and "static var transportReady: Bool" in widget_swift and "UIPasteboard.general.string" not in widget_swift[widget_swift.find("enum LumiWidgetStore"):], "free-signing widget fallback uses a persistent team-scoped named pasteboard, never the user's clipboard")
check("import Security" in widget_swift and "sharedKeychainAccessGroup" in widget_swift and "saveToSharedKeychain" in widget_swift and "kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly" in widget_swift and "SecItemUpdate" in widget_swift, "free-signing widget bridge uses a shared keychain access group when App Groups are stripped")
check("func suggestedEntities() async throws -> [LumiWidgetEntity] {\n        LumiWidgetStore.load().allEvents.map(LumiWidgetEntity.init(event:))" in widget_swift, "widget day picker suggests every saved day without requiring in-app selection")
check("static let blankID = \"__lumi_blank__\"" in widget_swift and "struct LumiDaysEmptyOptionQuery: EntityQuery" in widget_swift and "@Parameter(title: \"第 2 个日子\", query: LumiDaysEmptyOptionQuery())" in widget_swift and "var day5: LumiWidgetEntity?" in widget_swift and "if entity.isBlank { continue }" in widget_swift and "resolve(configuration.day1) ?? preferred.first ?? all.first" in widget_swift, "the first days-list slot is always shown; slots 2–5 expose an explicit non-showing option")
check("private func singleDayHero(_ event: LumiWidgetEvent) -> some View" in widget_swift and "entry.events.count == 1, let event = entry.events.first" in widget_swift and "height * 0.42" in widget_swift and "private func singleDayHero" in widget_swift and "中号和大号会自动放大成焦点排版" in all_swift, "a single remaining day gets a height-scaled focal layout in medium and large widgets instead of one sparse list row")
check("NSCalendarsFullAccessUsageDescription" in plist and "import EventKit" in all_swift and "requestFullAccessToEvents()" in all_swift and "calendarTitle = \"拾光 Lumi · 待办\"" in all_swift and "EKAlarm(relativeOffset: -10 * 60)" in all_swift and "EKAlarm(relativeOffset: 0)" in all_swift, "dated to-dos can be mirrored into a dedicated Apple Calendar with 10-minute-before and due-time alerts")
check("todoCalendarEnabled" in all_swift and "setTodoCalendarSyncEnabled" in all_swift and "calendarHandlesTodoReminders" in all_swift and "content.interruptionLevel = .timeSensitive" in all_swift and "content.subtitle = subtitle" in all_swift, "calendar ownership avoids duplicate todo notifications and important to-dos get richer time-sensitive local alerts")
check("private static let impactGenerator" in all_swift and "impactGenerator.impactOccurred(intensity: 0.82)" in all_swift and "static func prepare()" in all_swift and "LumiFeedback.prepare()" in all_swift, "haptic generators are reused and pre-warmed for lower-latency touch feedback")
check("dailyQuoteNotificationPrefix" in all_swift and "for weekday in 1...7" in all_swift and "content.body = LumiLogic.quote(at: fireDate, shift: state.quoteShift)" in all_swift and "setDailyQuoteEnabled" in all_swift and "LumiDailyQuoteEnabledV1" in all_swift, "a different local daily quote repeats every weekday at 08:30 and can be switched off independently")
check(
    "dailyNoteReminderEnabled" in all_swift and "LumiDailyNoteReminderEnabledV1" in all_swift
    and "dailyNoteNotificationPrefix" in all_swift and "noteComponents.hour = 20" in all_swift
    and "setDailyNoteReminderEnabled" in all_swift
    and "今日纸条" in all_swift and "停一下，写下今天的一句吧。" in all_swift,
    "a daily note reminder repeats at 20:30, is persisted in UserDefaults and can be switched off independently"
)
check(
    "notificationPermissionState" in all_swift and "LumiNotificationPermissionState" in all_swift
    and "refreshNotificationPermissionState()" in all_swift
    and "UIApplication.openSettingsURLString" in all_swift
    and "系统通知被关闭了" in all_swift and "bell.slash.fill" in all_swift
    and "refreshNotificationPermissionState()" in (APP / "RootView.swift").read_text(encoding="utf-8"),
    "Settings shows a visible permission notice and an Open Settings button when system notifications are denied, refreshed on foreground"
)

check("let overdue = due.addingTimeInterval(5 * 60)" in all_swift and "unfinishedTodoCount" in all_swift and "已经过了截止时间。你还有 %lld 条未办。" in all_swift and "requests.count < 63" in all_swift, "five minutes after a deadline Lumi sends an overdue summary that counts all unfinished to-dos, while respecting the 64-request budget")
check("忘记密码？" in all_swift and "func resetForForgottenPasscode()" in all_swift and "LumiPasscodeStore.clear()" in all_swift and "重置整个应用" in all_swift, "the lock screen offers a confirmed full-app reset for a forgotten passcode")
check("func rebuild(from state: AppState) async" in all_swift and "LumiTimelineBuilder.make(assets: assets, state: state, language: language)" in all_swift and '"拍摄时间未知", language: language' in all_swift, "photo timeline snapshots are built off the main actor for large libraries")
check("TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: reduceMotion || paused))" in all_swift and "1.0 / 24.0" not in all_swift, "the analog clock now sweeps at 60 fps and pauses behind the launch splash")
check("数据与 iCloud 备份" in all_swift and "导出完整数据包" in all_swift and "完整数据包包含" in all_swift and "系统分享面板" in all_swift, "full-backup UI explains the working iCloud Drive path and local-photo inclusion")
check("LumiBackupPackage" in all_swift and "formatName = \"lumi-ios-full-backup\"" in all_swift and "var photos: [String: Data]" in all_swift and "var ai: LumiBackupAISidecar?" in all_swift, "full backup envelope carries AppState, local photos and AI chat sidecar")
check("LumiPhotoStore.allPhotos()" in all_swift and "LumiPhotoStore.writeImported(named: name, data: data)" in all_swift and "removeUnavailableSystemPhotos" in all_swift and "existingAssetIDs" in all_swift, "full backup exports local photo files and filters orphaned system-photo notes on import")
check("nonisolated static func decodeBackup(_ data: Data) -> LumiBackupImport?" in all_swift and "private func readBackupFile(at url: URL) async -> Data?" in all_swift and "NSFileCoordinator().coordinate(readingItemAt: url" in all_swift and "Task.detached(priority: .userInitiated)" in all_swift and "isReadingBackup" in all_swift and "正在读取备份…" in all_swift, "backup files are read/decoded off the main actor with security scope and a file coordinator so slow iCloud reads cannot freeze the picker")
check("allowedContentTypes: [.data]" in all_swift and "LumiBackup: picker returned %ld URL(s)" in all_swift and "LumiBackup: picker failed: %@" in all_swift, "the file importer accepts provider-specific backup UTIs and records whether the picker returns a URL")
check("for _ in 0..<160" in all_swift and "ubiquitousItemDownloadingStatusKey" in all_swift and "iCloud wait finished status" in all_swift and "let scoped = url.startAccessingSecurityScopedResource()" in all_swift, "security scope is acquired on the caller, and iCloud placeholders are downloaded and awaited off-main before reading")
check('appendingPathComponent("lumi-full-backup-\\(formatter.string(from: Date())).txt")' in all_swift and "备份文件导出为 .txt" in all_swift and "旧版 .json 备份也可以直接选" in all_swift, "exports use the universally readable UTF-8 .txt extension while old .json backups remain importable")
check("backupReadToken += 1" in all_swift and "guard token == backupReadToken else { return }" in all_swift and ".disabled(isReadingBackup)" not in all_swift, "the import button remains tappable during a slow read and new selections supersede older ones")
check("nonisolated static func latestLocalBackupURL() -> URL?" in all_swift and "backupDir.appendingPathComponent(url.lastPathComponent)" in all_swift and "从 App 内最近备份恢复（无需选文件）" in all_swift and "LumiStore.latestLocalBackupURL()" in all_swift and "还没有 App 内备份" in all_swift, "exports are also kept inside the app and a one-tap recent-backup restore bypasses the Files picker entirely")
check("guard speechDraftActive else { return }" in all_swift and "stopDictationForSend()" in all_swift and "private func stopDictationForSend()" in all_swift and "startToken == token" in all_swift and "if let recognized, self.isRecording" in all_swift, "sending a chat message stops dictation immediately and late recognition cannot refill the cleared composer")
check("data.count <= LumiBackupPackage.maximumFileBytes" in all_swift and "LumiBackupPackage.maximumFileBytes" in all_swift, "full backup limits are shared by file picker and decoder")
check("Designed & developed by Daniel." in all_swift and "v4.14" in all_swift, "Daniel credit is prominent on the About card")

# --- Audit v3 P1/P2 fixes layered onto 1.5.21 --------------------------------

check("UIFontMetrics.default.scaledValue(for: size)" in all_swift and "min(size * 1.6" in all_swift, "the shared font token responds to Dynamic Type with a bounded growth cap")
check("static var accentForeground: Color" in all_swift and "legibleRGB(" in all_swift and "contrastRatio(" in all_swift and all_swift.count("LumiTheme.accentForeground") >= 60, "accent text and selection marks use a contrast-safe adaptive token")
check("state.backup.json" in all_swift and "state.corrupt-" in all_swift and "private static func preparedState(" in all_swift and "recoveryNotice" in all_swift, "unreadable state is preserved, backed up and reported instead of being overwritten by samples")
check("preserveCorruptState" in all_swift and "try? FileManager.default.copyItem(at: fileURL, to: backupURL)" in all_swift, "the previous good state is kept before each replacement write")
check("struct LumiDateStamp" in all_swift and "var dateStamp: LumiDateStamp? = nil" in all_swift and "func rebaseEventDatesForTimeZoneChange()" in all_swift and "store.rebaseEventDatesForTimeZoneChange()" in all_swift, "events keep wall-clock date stamps and rebase after a time-zone change")
check("import UniformTypeIdentifiers" in all_swift and ".fileImporter(" in all_swift and "func decodeBackup(_ data: Data)" in all_swift and "func applyImportedState(" in all_swift and "state.before-import.json" in all_swift, "Settings can import a confirmed JSON backup and keeps a rollback copy")
check("originalPhotoFileNames" in all_swift and "originalPhotoFileNames.subtracting(referenced)" in all_swift, "cancelling an event edit no longer deletes its legacy photo files")
check("aiSuccessfulResultMessage" in all_swift and "已执行：\\(done)" in all_swift and "persistAIHistory()" in all_swift, "successful AI writes are persisted in history before the next model round")
check("sendTask?.cancel()" in all_swift and "func cancelSending()" in all_swift and "if Task.isCancelled { return }" in all_swift and "store.cancelAIPendingApproval()" in all_swift, "closing or stopping the AI sheet cancels the in-flight request and pending approval")
check("@AccessibilityFocusState private var approvalFocus" in all_swift and ".accessibilityAddTraits(.isModal)" in all_swift and "ScrollView(.vertical)" in all_swift and "detailHeight" in all_swift, "AI approval is a focusable modal with a scrollable detail and fixed action buttons")
check("@Published var isStarting = false" in all_swift and "guard !isRecording, !isStarting else" in all_swift and "speech.isStarting" in all_swift, "voice dictation ignores repeat taps while permissions and engine startup are in flight")
check("let enabled = !state.settings.notifications" in all_swift and "round's saved total while paused" in all_swift and "cancelTimerNotification()" in all_swift, "toggling reminders corrects the running timer notification immediately")
check("if state.widgetFeaturedEventID == id { state.widgetFeaturedEventID = nil }" in all_swift and "state.widgetEventIDs?.removeAll { $0 == id }" in all_swift, "deleting a day also clears its widget selections")
check("let updated = SecItemUpdate(query as CFDictionary, changes as CFDictionary)" in all_swift and "if updated == errSecSuccess { return true }" in all_swift, "Keychain writes update in place instead of deleting the old secret first")
check("configuredFlagKey" in all_swift and "UserDefaults.standard.bool(forKey: configuredFlagKey)" in all_swift and "normalize(raw, kind: kind)" in all_swift, "passcode availability fails closed and custom passcodes normalise consistently")
check("Calendar.current" not in all_swift, "app date logic uses the unified Gregorian calendar")
check(".accessibilityLabel(\"日期与时间\")" in all_swift and "DatePicker(\"\", selection: date" in all_swift and ".accessibilityLabel(L10n(title))" in all_swift, "date pickers expose their field names to VoiceOver")
check("UIAccessibility.post(notification: .announcement, argument: message.text)" in all_swift, "toast content is announced to VoiceOver")
check("confirmClearNote" in all_swift and 'confirmationDialog("清除这条照片备注？"' in all_swift, "clearing a long photo note asks for confirmation")
check("LumiPressStyle(scale: 0.975)" in all_swift and "LumiPressStyle(scale: 0.985)" in all_swift, "photo grid and detail surfaces show press feedback")
check("padding(.trailing, 112)" not in all_swift and "minimumScaleFactor(0.82)" in all_swift and "var size: CGFloat = 64" in all_swift, "hero title no longer compensates for an unused 112pt illustration gap")
check("viewForZooming" in all_swift and "TimelineVideoPlayerView" in all_swift, "existing zoom + video paths remain intact after audit changes")
check("var annual: Bool? = nil" in widget_swift and "func effectiveTarget(at date: Date)" in widget_swift and "annual: event.isAnnualCountdown" in all_swift, "annual countdown widgets advance to the next occurrence without reopening the app")
check("entry.layout == .note, !entry.event.note.isEmpty" in widget_swift and "entry.layout != .minimal" in widget_swift, "small widgets now honour all three layout styles")
check(".environment(\\.colorScheme, isAccessory ? hostColorScheme : .light)" in widget_swift and ".environment(\\.colorScheme, .light)" in widget_swift, "light-backed widgets use dark text in dark mode instead of dynamic white labels")
check("static var accentForeground: Color" in all_swift and "private static var cachedAccentForegroundColor" in all_swift, "accent foreground has a cached adaptive variant")
check("eventCardDetailButton" not in all_swift and ".onTapGesture { detailOpen = true }" not in (APP / "PlanViews.swift").read_text(encoding="utf-8") and 'Image(systemName: "doc.text.magnifyingglass")' in all_swift, "event card details have a dedicated accessible button instead of a nested tap gesture")
check("configuration.isPressed && !reduceMotion" in all_swift and "configuration.isPressed ? 0.86 : 1" in all_swift, "button styles drop scale/spring under Reduce Motion but keep press colour feedback")
check("pendingPhoto = nil\n        pendingPhotoData = nil\n        pendingAssetID = nil" in all_swift, "picking a new diary photo clears the previous pending attachment first")
check("accessibilityCustomActions" in all_swift and "@objc func accessibilityZoomIn" in all_swift and "accessibilityZoomReset" in all_swift and ".frame(width: 44, height: 44)" in all_swift, "the fullscreen photo viewer offers VoiceOver zoom actions and a 44pt close target")
check("candidateDays.first(where: { $0 >= elapsed })" in all_swift, "milestones keep the current day as today instead of skipping to the next candidate")
check("if !data.photos.isEmpty { colors.append(.teal) }" in all_swift and "if !data.videos.isEmpty { colors.append(.purple) }" in all_swift, "calendar video markers use the same colour in all and video filters")

# --- 1.5.24: 1,018-item iOS audit, P0 + first P1 batch -----------------------

intents = (WIDGETS / "LumiWidgetIntents.swift").read_text(encoding="utf-8")
store = (APP / "Store.swift").read_text(encoding="utf-8")
passcode = (APP / "Passcode.swift").read_text(encoding="utf-8")
root = (APP / "RootView.swift").read_text(encoding="utf-8")
focus = (APP / "FocusView.swift").read_text(encoding="utf-8")
theme = (APP / "Theme.swift").read_text(encoding="utf-8")
models = (APP / "Models.swift").read_text(encoding="utf-8")
widgets = (WIDGETS / "LumiWidgetsBundle.swift").read_text(encoding="utf-8")

check("enum LumiDateSource" in intents and "case fixed" in intents and "@Parameter(title: \"固定日期（直接选日历日）\")" in intents and "var fixedDate: Date?" in intents, "P0: That Day widget has an independent fixed-date parameter")
check("var customTitle: String?" in intents and "var annual: Bool" in intents and "enum LumiFixedDateDisplay" in intents and "var fixedDisplay: LumiFixedDateDisplay?" in intents, "fixed-date widget can set title, yearly repeat and display mode")
check("configuration.dateSource" in widgets and "configuration.fixedDate" in widgets and 'id: "fixed-date"' in widgets and "isFixedDate: Bool" in widgets, "fixed-date widget renders without creating or loading a DayEvent")
check("calendar.startOfDay(for: candidate) >= today" in widgets and "condition > now || cal.isDate(candidate, inSameDayAs: now)" not in widgets and "candidate > now || cal.isDate(candidate, inSameDayAs: now)" in models, "annual dates use calendar-day semantics on app and widget")
check("if cal.isDate(target, inSameDayAs: now)" in models and "return Moment(state: .anniversaryToday" in models, "anniversary starting today is not mislabeled as not started before its saved hour")
check("anniversaryDays == nil" in widgets and ": entry.strings.elapsedLead" in widgets and "showsToday" in widgets and "anniversaryStartsToday" in widgets, "future anniversary widgets say waiting; day-one numbers are unified as Today")
check("paused: !state.timer.running" in store and "var paused: Bool? = nil" in widget_swift and "private var pausedNow: Bool" in widgets and "else if pausedNow" in widgets, "focus widget and snapshot preserve a real paused state")
check("let expired = LumiFocusEntry(" in widgets and "entries: [entry, expired]" in widgets, "focus widget timeline refreshes exactly when a running round ends")
check("var language: String? = nil" in widget_swift and "context.state.language" in widgets and "strings.backToLumiCycle" in widgets and "strings.pauseShort" in widgets, "live activity renders from localized tokens instead of stored Chinese")
check("self.language.rawValue" in store or "language: language.rawValue" in store, "widget and live activity snapshots carry the resolved app language")
check("private static func preferredSystemLanguage()" in store and "Locale.preferredLanguages" in store and "let languageWasUnset = state.settings.language == nil" in store, "first launch follows the device language and persists it")
check("static var deviceLanguageCode: String" in widgets and "snapshot.language ?? LumiWidgetStrings.deviceLanguageCode" in widgets, "widget fallback language follows the device instead of always zh-Hans")
check("Localizable.strings" in str(WIDGETS) or (WIDGETS / "Localization/en.lproj/Localizable.strings").exists(), "widget metadata has English localization resources")
check((WIDGETS / "Localization/en.lproj/Localizable.strings").exists() and (WIDGETS / "Localization/zh-Hant.lproj/Localizable.strings").exists(), "widget AppIntent metadata is translated in en and zh-Hant")
check((APP / "Localization/en.lproj/InfoPlist.strings").exists() and (APP / "Localization/zh-Hant.lproj/InfoPlist.strings").exists(), "system permission descriptions have InfoPlist.strings translations")
check((APP / "PrivacyInfo.xcprivacy").exists() and (WIDGETS / "PrivacyInfo.xcprivacy").exists() and "NSPrivacyTracking" in (APP / "PrivacyInfo.xcprivacy").read_text(encoding="utf-8"), "app and widget ship privacy manifests")

check("guard save(creatingBackup: false) else" in store and "try? manager.removeItem(at: backupURL)" in store and "try? manager.removeItem(at: preImportURL)" in store and "hasPrefix(\"state.corrupt-\")" in store and "LumiPhotoStore.removeAll()" in store, "P0: full reset writes a fresh state without backup rotation, then clears recovery copies and local photos")
check("private func save(creatingBackup: Bool = true) -> Bool" in store and "if creatingBackup, FileManager.default.fileExists" in store, "save can skip old-state backup rotation for a destructive reset")
check("guard save() else {" in store and "removedPhotoNames.forEach { LumiPhotoStore.remove(named: $0) }" in store and "guard store.saveEvent(event, isNew: isNew) else" in all_swift, "P0: event/diary deletions persist state before removing photo files")
check("guard save() else {" in store and "let oldFile = original.photoFileName" in all_swift and "if let oldFile, oldFile != entry.photoFileName" in all_swift, "AI diary edits remove old local photos only after persistence")
check("private static func safeURL(named name: String) -> URL?" in models and '!name.contains("..")' in models and "candidate.deletingLastPathComponent().standardizedFileURL == base" in models and "safeURL(named: name)" in models, "P1: imported photo filenames cannot escape the app Photos directory")
check("guard data.count <= LumiBackupPackage.maximumFileBytes else { return nil }" in store and "private static func isValidImportedState(" in store and "Set(imported.events.map(\\.id)).count == imported.events.count" in store and "(1...12).contains(settings.cycles)" in store, "P1: backup import is size-limited and validates IDs, timer ranges and stats")
check("data.count <= LumiBackupPackage.maximumFileBytes" in store and "备份文件超过 %lld MB" in all_swift and "package.photos.keys.allSatisfy({ LumiPhotoStore.isSafeFileName($0) })" in store, "P1: oversized backup files and unsafe photo paths are rejected before writing")

check("let hasRecord = load() != nil" in passcode and "static var lockoutRemaining: TimeInterval" in passcode and "failures >= 5" in passcode and "min(300, 30 * (1 <<" in passcode, "P1: passcode enablement follows the Keychain record and failed attempts are throttled")
check("hideForPrivacy" in root and "case .inactive:" in root and "store.lockIfNeeded()" in root and "zIndex(60)" in root, "P1: app switcher gets an opaque privacy cover before backgrounding")
check("let previousKey = LumiKeychain.apiKey()" in store and "let keyChanged = previousKey != trimmed" in store and "if keyChanged {" in store, "P1: changing or clearing the DeepSeek key clears the old chat context")
check("notificationTask?.cancel()" in store and "eventNotificationGeneration += 1" in store and "await previous?.value" in store and "generation == self.eventNotificationGeneration" in store, "P1: reminder rescheduling is generation-guarded and serialized")
check("for candidate in eligible where requests.count < eventBudget" in store and "for offset in offsets" in store and "for event in sorted.prefix(14)" not in store, "P1: every upcoming day gets a day-of reminder before extra early warnings")
check("L10n(event.kind == .countdown ? \"期待的日子快到了\" : \"纪念日提醒\")" in store and "L10nFormat(\"今天就是「%@」。\", event.title)" in store and "L10n(\"专注完成\")" in store, "P1: local notification titles and bodies go through localization")
check("let status = await requestNotificationPermissionIfNeeded()" in store and "status == .denied || status == .notDetermined" in store and "state.settings.notifications = false" in store, "P1: notification switch reflects denied system permission instead of promising delivery")
check("state.settings.language = language\n        LumiLocalization.current = language\n        if state.settings.notifications { rescheduleEventNotifications() }" in store, "changing language reschedules localized reminders")
check("let total = timer.totalDuration > 0 ? timer.totalDuration : LumiLogic.duration(for: mode, settings: store.state.settings)" in focus, "P1: paused focus card uses the round's saved total after settings duration changes")
check("@State private var loadingKey = \"\"" in theme and "guard !Task.isCancelled, loadingKey == key else { return }" in theme, "P1: recycled async image tasks cannot publish an old photo into a new row")

# --- 1.5.24 second pass: AI safety, speech and privacy -----------------------
ai_tools = (APP / "LumiAITools.swift").read_text(encoding="utf-8")
ai_intake = (APP / "LumiAIIntake.swift").read_text(encoding="utf-8")
check("if let rawID = args[\"event_id\"] as? String" in ai_tools and "guard matches.count == 1" in ai_tools and "let matches = state.events.enumerated().filter" in ai_tools, "P1: AI event lookup rejects stale IDs and ambiguous same-titled days")
check("rawParts.allSatisfy({ part in part.allSatisfy({ $0.isASCII && $0.isNumber }) })" in ai_tools and "parts.count == 2, parts[0].count == 2, parts[1].count == 2" in ai_tools and "let parts = value.split(separator: \"-\").compactMap" not in ai_tools, "P1: AI date/time parser accepts only strict YYYY-MM-DD and HH:MM")
check("event.annual = type == .countdown ?" in ai_tools and "只有倒数日可以每年重复" in ai_tools and "if event.kind == .anniversary, event.annual == true" in ai_tools, "P1: AI event writes never leave annual=true on anniversaries")
check("speechRecognizer.supportsOnDeviceRecognition" in ai_intake and "request.requiresOnDeviceRecognition = true" in ai_intake, "P1: dictation requests on-device recognition when supported")
check("await store.verifyClockIfNeeded()" not in root and "Network clock verification is opt-in" in root, "P1: launch no longer automatically contacts third-party clock servers")
check("<key>UIApplicationSupportsMultipleScenes</key>" in (APP / "Info.plist").read_text(encoding="utf-8") and "\t\t<false/>\n\t\t<key>UISceneConfigurations</key>" in (APP / "Info.plist").read_text(encoding="utf-8"), "P1: multi-window scene support is disabled for the single-file state store")

# --- 1.5.25: context consent / scope preview, input and AI write limits -----
root_source = (APP / "RootView.swift").read_text(encoding="utf-8")
approval_source = (APP / "LumiAIApproval.swift").read_text(encoding="utf-8")
check("struct AIDataScopeSheet: View" in root_source and "查看将发送的文本摘要" in root_source and "store.aiContextPreview()" in root_source and "同意并发送" in root_source, "P1: DeepSeek first send has a consent + context preview sheet")
check("@AppStorage(\"LumiAIDataConsentV1\")" in root_source and "if store.aiMode == .deepSeek, !aiDataConsent" in root_source and "showDataScope = true" in root_source and "beginSend(text:" in root_source, "P1: no DeepSeek request is sent before consent and the pending message only sends on confirm")
check("if aiShareEvents {" in store and "事件、日记与首页主卡：用户已关闭自动附带" in store and "if aiShareTodos {" in store and "if aiSharePhotoNotes {" in store and "if aiShareSettings {" in store and "setAIShareEvents(" in store, "P1: automatic context has independent event, todo, photo-note and settings toggles")
check("struct AIDataScopeSheet" in root_source and "scopeToggle(title: \"日子、日记与主卡\"" in root_source and "scopeToggle(title: \"待办\"" in root_source and "scopeToggle(title: \"照片备注\"" in root_source and "scopeToggle(title: \"设置、专注与联网摘要\"" in root_source, "P1: the scope sheet exposes all four context categories")
check("store.aiMode == .local" in root_source and "这次会把 %lld 张本机压缩的图片发给 DeepSeek Flash 识图。" in root_source and "有照片没能准备好发送，请重选后再试。" in store and "\"type\": \"image_url\"" in store and "\"detail\": \"high\"" in store and "deepseek-flash" in store and "照片原图不会上传" not in root_source, "P1: attached photos become direct image_url input for deepseek-flash; the consent and privacy copy say the compressed images are uploaded")
check(
    "} onDecline: {" in root_source
    and "store.setAIMode(.local)" in root_source
    and "先用本机小光（不上传）" in root_source
    and "这次确认只出现一次" in root_source
    and "发送到 DeepSeek 前，确认一下" in root_source,
    "4.2 consent sheet explains itself in plain sections and lets the user decline into local mode without blocking the app",
)
check(
    "if isSending { aiDataConsent = true }" in root_source
    and "let isSending = pendingSendText != nil" in root_source
    and "保存范围" in root_source,
    "4.2 opening or saving Scope is not treated as send consent; consent is recorded only when an actual send is confirmed",
)
check(
    "func refreshAIBalance(force: Bool = false)" in store
    and "https://api.deepseek.com/user/balance" in store
    and "request.setValue(\"Bearer \" + key, forHTTPHeaderField: \"Authorization\")" in store
    and "nonisolated private static func parseAIBalance" in store
    and "if !trimmed.isEmpty { refreshAIBalance(force: true) }" in store
    and "if trimmed.isEmpty || keyChanged { resetAIBalanceState() }" in store,
    "4.2 DeepSeek balance uses the official user/balance endpoint with the Keychain key and resets when the key changes",
)
check(
    "DeepSeek 余额" in root_source
    and "refresh-ai-balance" not in root_source
    and "store.refreshAIBalance(force: true)" in root_source
    and "aiBalanceLoading" in root_source
    and "查询失败，点刷新重试" in root_source,
    "4.2 the DeepSeek chat shows the remaining balance and a retryable refresh control",
)
check("value.count > 4000" in root_source and "String(value.prefix(4000))" in root_source and "Text(\"\\(draft.count)/4000\")" in root_source and "guard text.count <= 4000" in root_source, "P1: message input is capped at 4,000 characters with a visible counter and no silent send")
check("备注最多 180 个字符；请缩短后再试，不会悄悄截断。" in ai_tools and "今日纸条最多 160 个字符；请缩短后再试，不会悄悄截断。" in ai_tools and "照片备注最多 1000 个字符；请缩短后再试，不会悄悄截断。" in ai_tools and "待办说明最多 500 个字符；请缩短后再试，不会悄悄截断。" in ai_tools, "P1: AI note/sticky/photo-note/todo writes reject overlong input before confirmation")
check("let rawTime = aiApprovalText(args, \"due_time\")" in approval_source and "let effectiveTime = rawTime.isEmpty" in approval_source and "截止时间：\\(old) → \\(raw)" in approval_source, "P1: update_todo approval shows the effective old time when only due_date is supplied")

# --- 1.5.26: real photo-asset validation, keychain accessibility ------------
check("static func assetExists(_ identifier: String) -> Bool" in models and "PHAsset.fetchAssets(withLocalIdentifiers: [cleaned]" in models, "P1: AI photo references can be validated against the system Photos library")
check("if !photoAssetID.isEmpty, !LumiPhotoLibrary.assetExists(photoAssetID)" in ai_tools and "guard LumiPhotoLibrary.assetExists(trimmed)" in ai_tools and "guard LumiPhotoLibrary.assetExists(assetID)" in ai_tools, "P1: add/update diary and photo-note AI writes reject fabricated photo asset IDs")
check("kSecAttrAccessibleWhenUnlockedThisDeviceOnly" in models and "kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly" not in models, "P1: DeepSeek API Key is accessible only while the device is unlocked")

# --- 1.5.27: real-device feedback: clock wrap, hot fallback, note dismiss, todo notifications ---
today_source = (APP / "TodayView.swift").read_text(encoding="utf-8")
photo_source = (APP / "PhotoTimeline.swift").read_text(encoding="utf-8")
online_source = (APP / "OnlineService.swift").read_text(encoding="utf-8")
check('.frame(width: 27, alignment: .leading)' not in today_source and '.fixedSize(horizontal: true, vertical: false)' in today_source and '.frame(minWidth: 40, alignment: .leading)' in today_source, "clock seconds stay on one line instead of wrapping :05 into two rows")
check('"https://uapis.cn/api/v1/misc/hotboard?type=xiaohongshu"' in online_source and '(object["list"] as? [[String: Any]])' in online_source and 'Lumi/1.5.27 (iPhone; iOS)' in online_source, "Xiaohongshu feed has an independent fallback source and accepts list-shaped JSON")
check('"暂时没连上热点服务，点右上角刷新再试一次；也可以先切到微博热搜。"' in today_source and 'store.hotError' in today_source, "hot card explains a failed refresh instead of only saying it is on the way")
check('private func save() {\n        store.setPhotoNote(assetID: assetID, text: draft)\n        editorFocused = false\n        dismiss()\n    }' in photo_source, "saving a photo note saves then dismisses the sheet")
check('"待办提醒"' in store and '"「%@」还有 10 分钟到截止时间。"' in store and '"「%@」到时间了。"' in store and 'for todo in datedTodos where requests.count < 63' in store, "dated unfinished to-dos schedule 10-minute, due-time and five-minute-overdue local reminders")
check('rescheduleEventNotifications()' in store[store.find('func addTodo('):store.find('func chooseFeatured(')] and 'addTodo(' in store and 'updateTodo(' in store, "adding/editing/completing/deleting a todo refreshes its reminders")

# --- 1.5.28: Emil-inspired motion pass ----------------------------------------
todo_source = (APP / "TodoView.swift").read_text(encoding="utf-8")
check("enum LumiMotion {" in theme and "static let press = Animation.snappy(duration: 0.16, extraBounce: 0)" in theme and "static let tab = Animation.snappy(duration: 0.24, extraBounce: 0)" in theme and "static let toastOut = Animation.smooth(duration: 0.18)" in theme, "motion tokens centralize press, tab, toast and numeric timing")
check("LumiMotion.press" in theme and "spring(response: 0.22, dampingFraction: 0.72)" not in theme and theme.count("LumiMotion.press") >= 3, "button press feedback uses 160ms zero-bounce snap feedback without overshoot")
check("reduceMotion ? nil : LumiMotion.tab, value: store.tab" in root_source and "LumiMotion.modal, value: store.aiPendingApproval?.id" in root_source and "withAnimation(LumiMotion.quick)" in root_source, "tab indicator, approval card and key editor share consistent motion tokens")
check("withAnimation(LumiMotion.toastIn)" in store and "withAnimation(LumiMotion.toastOut)" in store, "toasts use transition-based enter/exit motion with symmetric path")
check("LumiMotion.numeric, value: displayDays" in today_source and "LumiMotion.numericFast, value: remaining" in all_swift and "LumiMotion.numeric, value: value" in today_source and "LumiMotion.numericFast, value: second" in today_source, "countdown, focus time and clock digits use consistent numeric transitions")
check("@Environment(\\.accessibilityReduceMotion) private var reduceMotion" in todo_source and "reduceMotion ? .opacity : .scale(scale: 0.85).combined(with: .opacity)" in todo_source and "withAnimation(reduceMotion ? nil : LumiMotion.quick)" in root_source, "checkbox and AI message delete keep a gentler reduced-motion variant")
check("withAnimation(reduceMotion ? nil : LumiMotion.quick) { shift += 1 }" in today_source and "guard !reduceMotion else { return }" in focus, "editorial rotation and focus celebration respect Reduce Motion")
check("VStack {\n                Spacer()\n                FloatingTabBar(namespace: tabNamespace)" in root_source and ".ignoresSafeArea(edges: .bottom)" in root_source and ".background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))" in root_source and ".padding(.horizontal, 18)" in root_source and ".shadow(color: .black.opacity(0.15), radius: 20, x: 0, y: 9)" not in root_source, "original floating frosted-glass capsule is restored while page content flows underneath its transparent surround")
check("Carry a little ambient colour through the home-indicator" in theme and "center: .bottom, startRadius: 24, endRadius: 300" in theme, "bottom safe area continues the page ambient gradient instead of a flat black band")
check(
    "static let tabContentBottomClearance: CGFloat = 132" in theme
    and ".padding(.bottom, LumiLayout.tabContentBottomClearance)" in today_source
    and (APP / "PlanViews.swift").read_text(encoding="utf-8").count(".padding(.bottom, LumiLayout.tabContentBottomClearance)") == 2
    and "padding(.bottom, LumiLayout.tabContentBottomClearance)" in photo_source
    and "padding(.bottom, LumiLayout.tabContentBottomClearance)" in (APP / "FocusView.swift").read_text(encoding="utf-8")
    and "for candidate in eligible where requests.count < eventBudget" in store,
    "all root tab scroll views share the 132pt bottom clearance token to clear the overlaying glass bar",
)
check(
    (APP / "SettingsSheet.swift").read_text(encoding="utf-8").count(".padding(.bottom, LumiLayout.tabContentBottomClearance)") == 5
    and (APP / "LumiHealthViews.swift").read_text(encoding="utf-8").count(".padding(.bottom, LumiLayout.tabContentBottomClearance)") == 1 and ".padding(.bottom, LumiLayout.sleepScrollBottomClearance)" in (APP / "LumiHealthViews.swift").read_text(encoding="utf-8")
    and ".padding(.bottom, LumiLayout.tabContentBottomClearance)" in (APP / "TodoView.swift").read_text(encoding="utf-8")
    and "padding(.bottom, LumiLayout.tabContentBottomClearance)" in photo_source
    and "Each pushed Tools page owns its bottom runway inside its ScrollView." in (APP / "SettingsSheet.swift").read_text(encoding="utf-8")
    and ".safeAreaInset(edge: .bottom, spacing: 0)" not in (APP / "SettingsSheet.swift").read_text(encoding="utf-8"),
    "4.3 every pushed Tools page owns explicit 132pt bottom padding inside its ScrollView (safeAreaInset on NavigationStack was unreliable)",
)

check(".supportedFamilies([.systemSmall, .systemMedium, .systemLarge])" in widgets and "smallContent" in widgets and "private var visibleCount: Int { family == .systemLarge ? 5 : (family == .systemMedium ? 3 : 1) }" in widgets and "widgetBackdrop(backdropColor)" in widgets, "the anniversary + countdown list widget now has a compact 2x2 small layout with the first day as a hero")

check("struct LumiDailyNote" in all_swift and "var dailyNotes: [LumiDailyNote]?" in all_swift and "func dailyNotes(on date: Date)" in all_swift and "func addDailyNote" in all_swift and "func deleteDailyNote" in all_swift and "TimelineView(.periodic(from: .now, by: 30))" in all_swift and "DailyNotesHistorySheet" in all_swift and "setTodayDailyNotes(text)" in all_swift, "daily notes are date-scoped, support multiple entries, migrate the old sticky note, and keep AI updates on today's notes")
check("struct LumiSleepRecord" in all_swift and "struct LumiGradeRecord" in all_swift and "var sleepRecords: [LumiSleepRecord]?" in all_swift and "var gradeRecords: [LumiGradeRecord]?" in all_swift and "SleepTrackerView" in all_swift and "GradeTrackerView" in all_swift and "BarMark(" in all_swift and "LineMark(" in all_swift and "subjectBarChart" in all_swift, "sleep and grade trackers persist optionally and offer line, bar and table trend views")
check("SleepTrackerView().environmentObject(store)" in settings_source and "GradeTrackerView().environmentObject(store)" in settings_source and "row(\"睡眠记录\"" in settings_source and "row(\"成绩记录\"" in settings_source, "both trackers are reachable from the Tools tab")
check("\"list_grade_records\"" in all_swift and "\"create_grade_record\"" in all_swift and "\"update_grade_record\"" in all_swift and "\"delete_grade_record\"" in all_swift and "aiCreateGradeRecord" in all_swift and "create_grade_record\", \"update_grade_record\", \"delete_grade_record\"" in all_swift, "小光 can list, add, update and delete grade records through confirmation-gated tools")
check("AIChatSheet(initialDraft: L10n(\"帮我记一条成绩：\"))" in all_swift and "小光代记" in all_swift and "case \"create_grade_record\":" in all_swift and "case \"update_grade_record\":" in all_swift and "case \"delete_grade_record\":" in all_swift, "the grade page offers a prefilled 小光代记 entry and local approval cards describe grade changes")
check("var deepMinutes: Int? = nil" in all_swift and "var lightMinutes: Int? = nil" in all_swift and "var remMinutes: Int? = nil" in all_swift and "var awakeMinutes: Int? = nil" in all_swift and "var sleepScore: Int? {" in all_swift and "睡眠阶段（手表 / 手环，选填）" in all_swift, "sleep records accept optional deep, light, REM and awake minutes and compute a local reference score without breaking older saved records")
check("\"list_sleep_records\"" in all_swift and "aiListSleepRecords" in all_swift and "小光解读睡眠" in all_swift and "AIChatSheet(initialDraft: aiSleepDraft)" in all_swift and "aiSleepScreenshotCard" in all_swift and "睡眠结构" in all_swift, "sleep stages feed the 小光解读睡眠 and sleep-screenshot entries plus the list_sleep_records read tool")
check("\"create_sleep_record\"" in all_swift and "aiCreateSleepRecord" in all_swift and "wakeCount: Int?" in all_swift and "awakePeriods: String?" in all_swift and "传睡眠截图，我帮你填" in all_swift and "case \"create_sleep_record\":" in all_swift and "@State private var range = 2" in all_swift, "sleep screenshots can be recorded through a confirmation-gated create_sleep_record tool, with night-wake fields and an all-records default")

# --- 4.0: expired one-off countdown becomes a real anniversary -------------
check(
    "static func promotePassedCountdowns(in state: inout AppState, at now: Date = Date()) -> [DayEvent]" in models
    and "event.kind == .countdown, !event.isAnnualCountdown" in models
    and "event.kind = .anniversary" in models
    and "state.events[index] = event" in models,
    "one-off countdowns that reached their date/time become anniversaries; annual countdowns are exempt",
)
check(
    "LumiLogic.promotePassedCountdowns(in: &state, at: now)" in store
    and "let promotedCountdowns = LumiLogic.promotePassedCountdowns(in: &promotionCandidate, at: current)" in store
    and "if daysSegment == .countdowns { daysSegment = .anniversaries }" in store,
    "old/imported state and the live clock both promote expired countdowns; the Days segment follows them",
)

# --- 4.5: Lumi Cloud account, eight-category sync and in-app updates --------
cloud_service = (APP / "LumiCloudService.swift").read_text(encoding="utf-8")
cloud_codec = (APP / "LumiCloudCodec.swift").read_text(encoding="utf-8")
cloud_view = (APP / "LumiCloudView.swift").read_text(encoding="utf-8")
health_models = (APP / "LumiHealthModels.swift").read_text(encoding="utf-8")
check(
    "https://lumi.dyd20100909.online" in cloud_service
    and '"/auth/code"' in cloud_service and '"/auth/register"' in cloud_service
    and '"/auth/login"' in cloud_service and '"/auth/refresh"' in cloud_service
    and '"/auth/logout"' in cloud_service and '"/auth/password/reset"' in cloud_service
    and '"/sync/settings"' in cloud_service and '"/sync/manifest"' in cloud_service
    and '"/sync/" + category.rawValue' in cloud_service,
    "4.5 cloud client targets the shipped HTTPS service and the real auth/sync endpoints",
)
check(
    "enum LumiCloudCategory: String, CaseIterable, Identifiable" in cloud_codec
    and all('case ' + name in cloud_codec for name in ["days", "sleep", "grades", "todos", "notes", "focus", "preferences", "ai_chats"])
    and "enum LumiCloudCodec" in cloud_codec
    and "JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes])" in cloud_codec
    and "SHA256.hash(data: data)" in cloud_codec,
    "4.5 the eight canonical categories, sorted JSON and SHA-256 baseline hashes match the shared wire format",
)
check(
    "var syncID: String? = nil" in models
    and models.count("var syncID: String? = nil") == 4
    and "var syncID: String? = nil" in health_models
    and health_models.count("var syncID: String? = nil") == 3,
    "4.5 optional syncID fields are added to legacy-codable models without breaking old data",
)
check(
    "static func wireID" in cloud_codec and "syncID ?? id.uuidString" in cloud_codec
    and "if let uuid = UUID(uuidString: wire) { return (uuid, nil) }" in cloud_codec
    and "return (UUID(), wire)" in cloud_codec,
    "4.5 UUID-origin records keep their id while Windows/Android string ids round-trip via syncID",
)
check(
    "photoFileName: existingEntry?.photoFileName" in cloud_codec
    and "photoAssetID: existingEntry?.photoAssetID" in cloud_codec
    and "for entry in local where (entry.photoFileName != nil || entry.photoAssetID != nil)" in cloud_codec
    and "Photos are never uploaded." in cloud_codec,
    "4.5 days pull retains local photo references and photo-only diary entries; no photo bytes cross the wire",
)
check(
    "LumiCloudKeychain" in cloud_service
    and "kSecAttrAccessibleWhenUnlockedThisDeviceOnly" in cloud_service
    and "LumiCloudKeychain.save(next)" in cloud_service
    and "LumiCloudKeychain.load()" in cloud_service
    and "private static let profilesKey = \"LumiCloudProfilesV1\"" in cloud_service,
    "4.5 rotating access/refresh tokens live in Keychain; only non-secret revision/hash profiles use UserDefaults",
)
check(
    "catch let error as LumiCloudRequestError where error.status == 401" in cloud_service
    and "error.status == 409, error.code == \"revision_conflict\"" in cloud_service
    and "server[" in cloud_service and "error.status == 404 && error.code == \"not_found\"" in cloud_service,
    "4.5 401 triggers a single refresh/retry, 404 means no cloud copy, and 409 uses the server document for a user choice",
)
check(
    "if remoteRev == knownRev" in cloud_service and "if remoteRev > knownRev" in cloud_service
    and "let isFirst = knownHash == nil" in cloud_service
    and "conflicts = foundConflicts" in cloud_service
    and "resolveConflict" in cloud_service and "useCloud: Bool" in cloud_service,
    "4.5 sync compares revision and hash per category and stops on local+cloud changes instead of overwriting",
)
check(
    "func clearCloudData(_ categories: Set<LumiCloudCategory>)" in cloud_service
    and "json: [\"baseRevision\": latest.revision, \"enabled\": changes]" in cloud_service
    and "method: \"DELETE\", ifMatch: String(revision)" in cloud_service
    and "profile.categories[category.rawValue] = LumiCloudCategoryMeta(revision: 0, updatedAt: nil, bytes: 0, hash: nil)" in cloud_service
    and "struct LumiCloudClearView" in cloud_view
    and "只删云端，不动这台设备。" in cloud_view,
    "4.5 clear-cloud flow disables the chosen categories, deletes with If-Match, clears meta but keeps local data",
)
check(
    "func start(with store: LumiStore)" in cloud_service and "NWPathMonitor" in cloud_service
    and ".onChange(of: store.state)" in root and "cloud.localDidChange()" in root
    and "cloud.start(with: store)" in root and "cloud.foregrounded()" in root
    and "func localDidChange()" in cloud_service,
    "4.5 startup, state changes, foreground and network recovery all feed the debounced sync engine",
)
check(
    "struct LumiUpdateView" in cloud_view
    and "cloud.checkForUpdates()" in cloud_view
    and "UIApplication.shared.open(url)" in cloud_view
    and "/lumi/releases/ios/latest.json" in cloud_service
    and "where error.status == 404" in cloud_service
    and "updateBuildNumber: Int { 89 }" in cloud_service
    and "iOS 未签名安装包不能由 App 直接安装" in cloud_view,
    "4.5 update page reads the ios manifest, treats 404 as no update, compares build 89 and only opens the download URL",
)
check(
    "LumiCloudView()" in settings_source and "cloudCard" in settings_source
    and "LumiUpdateView()" in settings_source and 'Text("版本与更新")' in settings_source
    and "var cloud: LumiCloudManager" in root and "environmentObject(cloud)" in root
    and "LumiCloudManager()" in (APP / "LumiApp.swift").read_text(encoding="utf-8"),
    "4.5 Settings has both 拾光云 and 版本与更新 navigation entries with the manager injected",
)
check(
    "accessToken" not in models and "refreshToken" not in models,
    "4.5 cloud tokens are not part of AppState/models",
)

# --- 4.8: user support, in-app notifications and 15/60-day deletion -------
support_view = (APP / "LumiSupportView.swift").read_text(encoding="utf-8")
check(
    '"/support/thread?limit=\\(safeLimit)"' in cloud_service
    and '"&before=" + queryEncoded(before)' in cloud_service
    and '"/support/messages", method: "POST"' in cloud_service
    and '"clientMessageId": clientMessageId' in cloud_service
    and '"/support/read", method: "POST"' in cloud_service
    and '"upToMessageId": upToMessageId' in cloud_service
    and "struct LumiSupportThreadPage: Decodable" in cloud_service
    and "struct LumiSupportMessage" in cloud_service,
    "4.8 support client uses the shipped thread, send and read endpoints with limit/before and clientMessageId",
)
check(
    "struct LumiSupportView: View" in support_view
    and "loadSupportThread()" in support_view
    and "loadSupportThread(before: firstID)" in support_view
    and "markSupportRead(upToMessageId: latest.id)" in support_view
    and "clientMessageId: clientID" in support_view
    and "pendingClientID = UUID().uuidString" in support_view
    and "messages.append(contentsOf: fresh)" in support_view
    and "Task.sleep(nanoseconds: 20_000_000_000)" in support_view
    and "text.count > 2000" in support_view
    and "有问题可以给拾光留言" in support_view,
    "4.8 support view has bubbles, old-message before paging, stable client id retry, 2000-char cap and a 20s foreground poll",
)
check(
    "struct LumiNotificationsView" in support_view
    and "markNotificationsRead(ids: [id])" in support_view
    and "markAllNotificationsRead()" in support_view
    and "cloud.notificationUnreadCount" in support_view
    and 'Image(systemName: "bell")' in root
    and "showNotifications = true" in root
    and "cloud.isSignedIn" in root
    and "restartNotificationPolling()" in cloud_service
    and "25_000_000_000" in cloud_service
    and '"/notifications?limit=30"' in cloud_service
    and '"/notifications/read", method: "POST"' in cloud_service
    and "LumiCloudWireDate.date" in support_view
    and '"unreadCount"' in cloud_service,
    "4.8 notification list + top-bar badge poll only while signed in, mark one/all read and keep the server unread count",
)
check(
    "func requestAccountDeletion(password: String)" in cloud_service
    and '"/auth/account", method: "DELETE", json: ["password": password]' in cloud_service
    and 'result.status == "pending_deletion"' in cloud_service
    and "deletionNotice = deletion" in cloud_service
    and "let deletionCancelled: Bool?" in cloud_service
    and "if payload.deletionCancelled == true" in cloud_service
    and 'case "account_deleted"' in cloud_service
    and "struct LumiCloudDeletionOutcomeView" in support_view
    and "LumiAccountDeletionView()" in cloud_view
    and "LumiCloudDeletionOutcomeView(deletion: deletion)" in cloud_view
    and "15 天内" in support_view
    and "60 天" in support_view,
    "4.8 DELETE /auth/account uses the 200 pending_deletion result, auto-cancellation notice, account_deleted copy and a password-confirmed 15/60-day outcome page",
)


# --- 4.10: sleep tracker layout and multi-photo AI attachments ---------------
health_views = (APP / "LumiHealthViews.swift").read_text(encoding="utf-8")
sleep_view = health_views.split("struct SleepTrackerView")[1].split("private struct SleepRecordEditor")[0]
check(
    "private var sleepChartXAxisDates: [Date]" in sleep_view
    and "guard days.count > tickLimit else { return days }" in sleep_view
    and "AxisMarks(values: sleepChartXAxisDates)" in sleep_view
    and "Text(verbatim: sleepChartTickLabel(date))" in sleep_view
    and ".chartXScale(domain: sleepChartXDomain)" in sleep_view
    and "sleepChartTickLabel(_ date: Date) -> String" in sleep_view
    and ".frame(width: 210)" not in sleep_view
    and "AxisMarks(values: .automatic(desiredCount: 5))" not in sleep_view,
    "4.10 sleep chart has short M/D labels, capped sampled ticks, a padded x-domain and no fixed-width header picker",
)
check(
    'Picker("呈现方式", selection: $style)' in sleep_view
    and ".labelsHidden()" in sleep_view
    and ".frame(maxWidth: .infinity)" in sleep_view
    and "LazyVGrid(" in sleep_view
    and "GridItem(.adaptive(minimum: 118)" in sleep_view
    and "Text(\"单位：小时\")" in sleep_view
    and "虚线为所选范围的平均睡眠" in sleep_view
    and "可选多张手表 / 手环的睡眠截图" in sleep_view
    and "static let sleepScrollBottomClearance: CGFloat = tabContentBottomClearance + 28" in theme_source
    and ".padding(.bottom, LumiLayout.sleepScrollBottomClearance)" in sleep_view,
    "4.10 sleep header flows on two rows, stage tiles reflow on narrow screens, copy says multi-select and the bottom clearance is larger",
)
check(
    "@State private var pickedPhotos: [PhotosPickerItem] = []" in root_source
    and "maxSelectionCount: lumiAIPhotoLimit" in root_source
    and "private func addPickedPhotos(_ items: [PhotosPickerItem]) async" in root_source
    and "let id = assetID ?? \"data:\\(data.hashValue)\"" in root_source
    and 'Text(L10nFormat("已附 %lld 张", pendingPhotos.count))' in root_source
    and "最多可选 %lld 张照片，超出的没有添加。" in root_source
    and "有 %lld 张照片已经在附件里，没有重复添加。" in root_source
    and "emptyText && pendingPhotos.isEmpty" in root_source
    and "var attachmentCount: Int? = nil" in all_swift
    and "var attachmentThumbnails: [Data]? = nil" in all_swift
    and "AIAttachmentThumbnailGrid(data: photoThumbnails, isUser: isUser)" in root_source
    and "imageCount: pendingSendImages.count" in root_source
    and "AIDataScopeSheet(" in root_source
    and "这次会把 %lld 张本机压缩的图片发给 DeepSeek Flash 识图。" in root_source,
    "4.10 AI accepts a deduplicated multi-photo batch (max 6), shows a per-photo removable strip and count, and keeps the consent count honest",
)
check(
    "attachmentImages: [UIImage]" in store_source
    and "attachmentDataURLs" in store_source
    and "for dataURL in attachmentDataURLs {" in store_source
    and 'contentParts.append(["type": "image_url"' in store_source
    and '"model": attachmentDataURLs.isEmpty ? "deepseek-chat" : "deepseek-flash"' in store_source
    and "attachmentDataURLs.isEmpty ? \"deepseek-chat\" : \"deepseek-flash\"" in store_source
    and "func sendAIMessage(_ raw: String, attachmentImage: UIImage? = nil) async" in store_source
    and "userMessage.attachmentCount = attachmentImages.count" in store_source
    and "userMessage.attachmentThumbnails = aiAttachmentThumbnails(attachmentImages)" in store_source
    and "attachmentThumbnails" not in (cloud_codec[cloud_codec.find("case .ai_chats:"):cloud_codec.find("private static func appearanceWire")] if "case .ai_chats:" in cloud_codec else "")
    and 'out["attachmentCount"] = count' in cloud_codec
    and "message.attachmentThumbnails = existing.attachmentThumbnails" in cloud_codec
    and "message.attachmentCount = min(6, max(1, count))" in cloud_codec,
    "4.10 multi-image API payload uses one text part plus N image_url parts, retains the single-image wrapper, and never uploads thumbnail bytes",
)

# --- 4.11: real-device usability: lock grace, form/sheet preservation, type ---
inactive_block = root.split("case .inactive:", 1)[1].split("case .background:", 1)[0]
background_block = root.split("case .background:", 1)[1].split("case .active:", 1)[0]
check(
    "static let automaticLockGrace: TimeInterval = 120" in store
    and "static let cloudAuthLockGrace: TimeInterval = 300" in store
    and "backgroundLockTask" in root
    and "scheduleBackgroundLock()" in background_block
    and "store.lockIfNeeded()" not in inactive_block
    and "store.lockIfNeeded()" not in background_block
    and "finishBackgroundGrace()" in root,
    "4.11 short .inactive / app-switcher trips no longer lock; real background has a 120s grace (300s during cloud auth)",
)
check(
    "hideForPrivacy = false" in root
    and "if locked {" in root
    and "showSplash = false" in root
    and "if store.isLocked {" in root,
    "4.11 Face ID unlock clears the privacy cover and never replays the launch splash",
)
check(
    "LumiPrivacyCover" in root
    and "fullScreenCover(isPresented: $store.isLocked)" in settings_source
    and "get: { store.isLocked && !showSettings }" in root
    and "scenePhase != .active && !store.isLocked" in settings_source
    and "LumiPrivacyCover()" in settings_source,
    "4.11 Settings keeps its own lock cover (so NavigationStack and registration fields survive), and privacy covers the sheet",
)
check(
    "cloud.authFlowActive = true" in cloud_view
    and "cloud.authFlowActive = false" in cloud_view
    and "@Published var authFlowActive = false" in cloud_service,
    "4.11 verification-code flow is marked active so a short trip to Mail is not locked immediately",
)
check(
    "LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8)" in settings_source
    and "ScrollView(.horizontal, showsIndicators: false)" not in settings_source
    and "LazyVStack(alignment: .leading, spacing: 19)" in settings_source
    and "LumiTheme.font(size: 10.5" not in settings_source
    and "LumiTheme.font(size: 9.5" not in settings_source,
    "4.11 Settings shows all six fonts in two rows, raises small notes, and loosens section spacing",
)
check(
    'TextField("", text: $email)' in cloud_view
    and 'Text(verbatim: "name@example.com")' in cloud_view
    and ".foregroundStyle(LumiTheme.tertiaryLabel)" in cloud_view
    and ".allowsHitTesting(false)" in cloud_view,
    "4.11 the email example is an explicit grey placeholder, not a blue filled value",
)

# --- 4.12: verification code expiry / resend UX --------------------------------
check(
    "@State private var codeExpiresAt: Date?" in cloud_view
    and "result.expiresIn ?? 600" in cloud_view
    and "codeExpiresAt = Date().addingTimeInterval(TimeInterval(max(1, result.expiresIn ?? 600)))" in cloud_view
    and "if let expiry = codeExpiresAt, Date() >= expiry" in cloud_view
    and 'cloudError.code == "code_expired"' in cloud_view
    and 'cloudError.code == "code_invalid" && codeExpiresAt.map({ Date() >= $0 }) == true' in cloud_view
    and "或已超过 10 分钟有效期。请核对最新一封邮件，或重新获取。" in cloud_service,
    "4.12 verification codes use server expiresIn, stop obviously expired submits, and explain expiry vs typo",
)
check(
    cloud_view.count("if !errorText.isEmpty { errorText = \"\" }") >= 4
    and "code = \"\"" in cloud_view,
    "4.12 editing email/code/password clears stale error immediately and a successful resend clears the old code",
)

# --- 4.13: support replies open the thread that has the composer -----------------
check(
    'if item.kind == "support_reply" {' in all_swift
    and "showSupportThread = true" in all_swift
    and ".navigationDestination(isPresented: $showSupportThread)" in all_swift
    and 'Label(L10n("给拾光客服留言"), systemImage: "square.and.pencil")' in all_swift
    and 'Text(L10n("点按查看并回复"))' in all_swift,
    "4.13 消息 page has a compose entry and support_reply notifications open the support thread",
)

# --- 4.14: daily-note composer scrolls above the keyboard -----------------------
check(
    "ScrollViewReader { proxy in" in today_source
    and 'onComposingChange: { composing in' in today_source
    and 'proxy.scrollTo("today-daily-note-composer", anchor: .center)' in today_source
    and '.id("today-daily-note-composer")' in today_source
    and "var onComposingChange: (Bool) -> Void" in today_source
    and ".onChange(of: composing) { _, next in" in today_source,
    "4.14 今日纸条写一张：键盘弹出后自动把输入框滚到可见区域中间",
)

# --- 4.14: cloud + support controls have haptic feedback again -----------------
check(
    cloud_view.count("if store.state.settings.haptics { LumiFeedback.") >= 16
    and "LumiFeedback.selection()" in cloud_view
    and "set: { next in" in cloud_view
    and support_view.count("if store.state.settings.haptics { LumiFeedback.") >= 10
    and "@EnvironmentObject private var store: LumiStore" in cloud_view
    and "@EnvironmentObject private var store: LumiStore" in support_view,
    "4.14 拾光云与客服页的按钮/开关恢复触感反馈并遵守系统触感开关",
)

# --- 4.14: opening existing AI chat jumps to the newest messages ----------------
check(
    'guard !store.aiMessages.isEmpty else { return }' in root_source
    and 'proxy.scrollTo("ai-bottom", anchor: .bottom)' in root_source
    and "DispatchQueue.main.asyncAfter(deadline: .now() + 0.15)" in root_source
    and ".onChange(of: store.aiMessages.last?.id)" in root_source,
    "4.14 小光 AI 打开已有聊天时先滚动到最新消息，而不是停在最上面",
)

print()
print(f"checks={checks} errors={len(errors)} en_keys={len(en_strings)} zh_Hant_keys={len(zh_hant_strings)}")
if errors:
    print("FAILED:")
    for item in errors:
        print(" - " + item)
    sys.exit(1)
print("LUMI iOS 1.5 static regression: PASS")
