import Foundation
import SwiftUI
import AudioToolbox
import Security
import UIKit
import Photos

struct DiaryEntry: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var text: String
    var date: Date = Date()
    var photoFileName: String? = nil
    var photoAssetID: String? = nil
    /// Stable cross-platform cloud identifier. The local UUID remains the
    /// SwiftUI identity; this lets a Windows / Android string id survive a
    /// round trip without turning old saves or backups invalid.
    var syncID: String? = nil
}

/// A private note that lives only inside Lumi. It is keyed by the system
/// Photos local identifier, so the original photo is never copied or modified.
struct LumiPhotoNote: Codable, Equatable {
    var text: String
    var updatedAt: Date = Date()
}

/// A small, private to-do item that belongs beside the user's days. Optional
/// dates are deliberately plain dates instead of repeating notifications: a
/// to-do is a gentle intention, not another source of pressure.
struct LumiTodo: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var note: String = ""
    var dueDate: Date? = nil
    var isCompleted: Bool = false
    var createdAt: Date = Date()
    var completedAt: Date? = nil
    /// 0 = ordinary, 1 = important. Kept as an Int so future data can evolve.
    var priority: Int = 0
    var syncID: String? = nil
}

/// The wall-clock calendar fields of a day. Storing these beside the absolute
/// Date prevents "May 20" from drifting to May 19 or 21 after the phone
/// changes time zone. Old saved days are migrated lazily in LumiStore.
struct LumiDateStamp: Codable, Equatable {
    var year: Int
    var month: Int
    var day: Int
    var hour: Int
    var minute: Int

    init(date: Date, calendar: Calendar = LumiLogic.calendar) {
        year = calendar.component(.year, from: date)
        month = calendar.component(.month, from: date)
        day = calendar.component(.day, from: date)
        hour = calendar.component(.hour, from: date)
        minute = calendar.component(.minute, from: date)
    }

    func resolved(calendar: Calendar = LumiLogic.calendar) -> Date? {
        calendar.date(from: DateComponents(
            year: year, month: month, day: day, hour: hour, minute: minute
        ))
    }
}

enum LumiPhotoLibrary {
    /// Validate AI-provided asset references against the real local Photos
    /// library. This is a read-only existence check, not permission to edit.
    static func assetExists(_ identifier: String) -> Bool {
        let cleaned = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return false }
        return PHAsset.fetchAssets(withLocalIdentifiers: [cleaned], options: nil).count > 0
    }

    /// One batched lookup for imported photo notes and diary photo links. A
    /// local identifier is only meaningful if the system Photos library on
    /// this phone still has that asset.
    static func existingAssetIDs(_ identifiers: [String]) -> Set<String> {
        let wanted = Array(Set(identifiers.filter { !$0.isEmpty }))
        guard !wanted.isEmpty else { return [] }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: wanted, options: nil)
        var existing = Set<String>()
        assets.enumerateObjects { asset, _, _ in
            existing.insert(asset.localIdentifier)
        }
        return existing
    }

    /// Photos shown in the timeline are decoded at about 600 px.  A previous
    /// plain dictionary kept up to 180 images (plus full-resolution detail
    /// images) alive at once, which could quickly exhaust the phone's memory
    /// while scrolling.  A bounded NSCache evicts old thumbnails under pressure.
    private static let thumbnailCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 140
        cache.totalCostLimit = 56 * 1024 * 1024
        return cache
    }()
    private static let manager = PHCachingImageManager()
    static let timelineThumbnailSize = CGSize(width: 620, height: 620)

    static func requestAccessIfNeeded() async -> PHAuthorizationStatus {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined {
            return await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        return status
    }

    /// Reads the user's existing asset by local identifier. The photo stays in
    /// the system Photos library; Lumi keeps only this small identifier.
    static func image(for identifier: String, targetSize: CGSize) -> UIImage? {
        let key = cacheKey(identifier, targetSize)
        if let cached = thumbnailCache.object(forKey: key as NSString) { return cached }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil)
        guard let asset = assets.firstObject else { return nil }
        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        var result: UIImage?
        PHImageManager.default().requestImage(for: asset, targetSize: targetSize, contentMode: .aspectFill, options: options) { image, _ in
            result = image
        }
        if let result { cacheThumbnail(result, key: key) }
        return result
    }

    /// Thumbnail loading used by the system-library timeline. The returned
    /// image is a transient UI cache; Lumi never writes it to its disk.
    static func requestImage(
        for identifier: String,
        targetSize: CGSize,
        allowNetwork: Bool = true,
        contentMode: PHImageContentMode = .aspectFill
    ) async -> UIImage? {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject else {
            return nil
        }
        let key = cacheKey(identifier, targetSize)
        if let cached = thumbnailCache.object(forKey: key as NSString) { return cached }
        let options = requestOptions(allowNetwork: allowNetwork)
        final class Gate {
            private let lock = NSLock()
            private var resumed = false

            /// PhotoKit may deliver a degraded and a final image from different
            /// queues. Claiming the continuation under a lock makes sure it is
            /// resumed exactly once even when those callbacks overlap.
            func claim() -> Bool {
                lock.lock()
                defer { lock.unlock() }
                if resumed { return false }
                resumed = true
                return true
            }
        }
        let gate = Gate()
        let image: UIImage? = await withCheckedContinuation { continuation in
            manager.requestImage(
                for: asset,
                targetSize: targetSize,
                contentMode: contentMode,
                options: options
            ) { result, info in
                let degraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if degraded && !(info?[PHImageCancelledKey] as? Bool ?? false) { return }
                guard gate.claim() else { return }
                continuation.resume(returning: result)
            }
        }
        if let image {
            cacheThumbnail(image, key: key)
        }
        return image
    }

    static func requestFullImage(for identifier: String) async -> UIImage? {
        // A bounded decode keeps 48 MP originals from pushing the app over the
        // phone's memory limit.  3000 px is still sharp for the 6x viewer.
        await requestImage(
            for: identifier,
            targetSize: CGSize(width: 3000, height: 3000),
            allowNetwork: true,
            contentMode: .aspectFit
        )
    }

    static func fetchImageAssets() -> [PHAsset] {
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        // The timeline is the user's visual diary, so videos belong in it too.
        // Anything that cannot supply a thumbnail (audio, unknown media) is left out.
        options.predicate = NSPredicate(
            format: "mediaType == %d OR mediaType == %d",
            PHAssetMediaType.image.rawValue,
            PHAssetMediaType.video.rawValue
        )
        var assets: [PHAsset] = []
        let result = PHAsset.fetchAssets(with: options)
        result.enumerateObjects { asset, _, _ in assets.append(asset) }
        return assets
    }

    private static func requestOptions(allowNetwork: Bool) -> PHImageRequestOptions {
        let options = PHImageRequestOptions()
        options.isSynchronous = false
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = allowNetwork
        return options
    }

    private static func cacheKey(_ identifier: String, _ targetSize: CGSize) -> String {
        "\(identifier)|\(Int(targetSize.width))x\(Int(targetSize.height))"
    }

    private static func cacheThumbnail(_ image: UIImage, key: String) {
        guard image.size.width > 0, image.size.height > 0,
              image.size.width <= 1_000, image.size.height <= 1_000 else { return }
        let cost = image.cgImage.map { $0.bytesPerRow * $0.height }
            ?? Int(image.size.width * image.scale * image.size.height * image.scale * 4)
        thumbnailCache.setObject(image, forKey: key as NSString, cost: max(cost, 1))
    }

    /// Tell PhotoKit which timeline thumbnails will be needed next.  The cache
    /// window is small (see `LumiPhotoTimelineModel.noteVisible`) and is moved
    /// as the user scrolls, so smooth scrolling doesn't mean "load everything".
    static func startCachingTimelineThumbnails(for assets: [PHAsset]) {
        guard !assets.isEmpty else { return }
        manager.startCachingImages(
            for: assets,
            targetSize: timelineThumbnailSize,
            contentMode: .aspectFill,
            options: requestOptions(allowNetwork: true)
        )
    }

    static func stopCachingTimelineThumbnails(for assets: [PHAsset]) {
        guard !assets.isEmpty else { return }
        manager.stopCachingImages(
            for: assets,
            targetSize: timelineThumbnailSize,
            contentMode: .aspectFill,
            options: requestOptions(allowNetwork: true)
        )
    }
}

enum LumiPhotoStore {
    static var directory: URL {
        let manager = FileManager.default
        let base = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? manager.temporaryDirectory
        let directory = base.appendingPathComponent("Lumi/Photos", isDirectory: true)
        try? manager.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    static func save(data: Data) -> String? {
        let name = UUID().uuidString + ".jpg"
        do {
            try data.write(to: directory.appendingPathComponent(name), options: [.atomic, .completeFileProtection])
            return name
        } catch {
            return nil
        }
    }

    static func image(named name: String) -> UIImage? {
        guard let url = safeURL(named: name) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }

    /// Full backup: every local photo copy stored inside Lumi. System Photos
    /// originals are not here and are deliberately never copied.
    static func allPhotos() -> [String: Data] {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return [:] }
        var files: [String: Data] = [:]
        for url in urls {
            let name = url.lastPathComponent
            guard isSafeFileName(name),
                  let data = try? Data(contentsOf: url),
                  !data.isEmpty else { continue }
            files[name] = data
        }
        return files
    }

    /// Import writes into the existing photo directory and leaves unrelated
    /// old files in place. The pre-import rollback state therefore still has
    /// its photo files, and a failed import never deletes current pictures.
    static func writeImported(named name: String, data: Data) -> Bool {
        guard isSafeFileName(name), !data.isEmpty,
              let url = safeURL(named: name) else { return false }
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            return true
        } catch {
            return false
        }
    }

    static func remove(named name: String) {
        guard let url = safeURL(named: name) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    static func isSafeFileName(_ name: String) -> Bool {
        safeURL(named: name) != nil
    }

    /// Imported backup strings must never escape Application Support/Lumi/Photos.
    /// Only a single plain JPEG filename inside that directory is accepted.
    private static func safeURL(named name: String) -> URL? {
        guard !name.isEmpty, name.count <= 100,
              name == (name as NSString).lastPathComponent,
              !name.contains(".."), !name.contains("/"), !name.contains("\\") else { return nil }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        guard name.unicodeScalars.allSatisfy({ allowed.contains($0) }),
              (name as NSString).pathExtension.lowercased() == "jpg" else { return nil }
        let base = directory.standardizedFileURL
        let candidate = base.appendingPathComponent(name).standardizedFileURL
        guard candidate.deletingLastPathComponent().standardizedFileURL == base else { return nil }
        return candidate
    }

    /// Used by a confirmed full reset only after the fresh state has been
    /// persisted, so an interrupted reset cannot leave the live state pointing
    /// at photos that have already disappeared.
    static func removeAll() {
        let manager = FileManager.default
        guard let urls = try? manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        for url in urls { try? manager.removeItem(at: url) }
    }
}

enum LumiAIEngine: String, Codable, Equatable, Hashable {
    case local
    case deepSeek
}

struct AIMessage: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var role: String
    var text: String
    var createdAt: Date = Date()
    var attachmentLabel: String? = nil
    var attachmentSummary: String? = nil
    /// Number of photos in this message. Optional so 4.9 and older chat
    /// history decodes unchanged; a legacy single-photo message has a label or
    /// summary but no count and is treated as one.
    var attachmentCount: Int? = nil
    /// Tiny local-only thumbnails so chat history can show what was attached.
    /// These JPEG bytes are never added to the cloud export or sent to a model.
    var attachmentThumbnails: [Data]? = nil
    /// Optional for backward compatibility with chat history saved before
    /// 1.5.21. `nil` means the source was not recorded (legacy DeepSeek chat).
    var engine: LumiAIEngine? = nil
    var syncID: String? = nil
}

/// A human-readable description of one data-changing tool call. 小光 never
/// writes through a mutating tool directly: the chat shows this card first
/// and the tool only runs after the user explicitly approves it.
struct AIApprovalRequest: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let detail: String
    let icon: String
    let destructive: Bool
}

enum LumiKeychain {
    private static let service = "com.lumi.moments.deepseek"
    private static let account = "apiKey"

    static func apiKey() -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword as String,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    @discardableResult
    static func setAPIKey(_ value: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword as String,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if value.isEmpty {
            let status = SecItemDelete(query as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        guard let data = value.data(using: .utf8) else { return false }
        let changes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String,
        ]
        let updated = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
        if updated == errSecSuccess { return true }
        if updated == errSecItemNotFound {
            var add = query
            add.merge(changes) { _, new in new }
            return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        }
        return false
    }
}

// MARK: - Core types

enum EventKind: String, Codable, CaseIterable, Identifiable {
    case countdown
    case anniversary

    var id: String { rawValue }
    var title: String { L10n(self == .countdown ? "倒数日" : "纪念日") }
    var symbol: String { self == .countdown ? "hourglass" : "heart.fill" }
}

enum LumiEventCategory: String, Codable, CaseIterable, Identifiable {
    case life, work, study, anniversary, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .life: return L10n("生活")
        case .work: return L10n("工作")
        case .study: return L10n("学习")
        case .anniversary: return L10n("纪念日")
        case .other: return L10n("其他")
        }
    }

    var symbol: String {
        switch self {
        case .life: return "house.fill"
        case .work: return "briefcase.fill"
        case .study: return "book.fill"
        case .anniversary: return "gift.fill"
        case .other: return "tag.fill"
        }
    }
}

enum LumiColor: String, Codable, CaseIterable, Identifiable {
    case rose, peach, sage, ocean, violet, gold
    case mint, sky, lemon, sakura, lavender, coral

    var id: String { rawValue }

    var name: String {
        switch self {
        case .rose: return L10n("蔷薇")
        case .peach: return L10n("蜜桃")
        case .sage: return L10n("鼠尾草")
        case .ocean: return L10n("海盐")
        case .violet: return L10n("紫藤")
        case .gold: return L10n("晨曦")
        case .mint: return L10n("薄荷绿")
        case .sky: return L10n("晴空")
        case .lemon: return L10n("柠檬")
        case .sakura: return L10n("樱花")
        case .lavender: return L10n("薰衣草")
        case .coral: return L10n("珊瑚")
        }
    }

    var colors: [Color] {
        switch self {
        case .rose:
            return [Color(red: 0.87, green: 0.42, blue: 0.52), Color(red: 0.95, green: 0.70, blue: 0.74)]
        case .peach:
            return [Color(red: 0.89, green: 0.56, blue: 0.33), Color(red: 0.96, green: 0.78, blue: 0.62)]
        case .sage:
            return [Color(red: 0.37, green: 0.60, blue: 0.50), Color(red: 0.67, green: 0.82, blue: 0.74)]
        case .ocean:
            return [Color(red: 0.36, green: 0.56, blue: 0.77), Color(red: 0.66, green: 0.79, blue: 0.92)]
        case .violet:
            return [Color(red: 0.56, green: 0.47, blue: 0.81), Color(red: 0.77, green: 0.71, blue: 0.94)]
        case .gold:
            return [Color(red: 0.77, green: 0.59, blue: 0.27), Color(red: 0.93, green: 0.82, blue: 0.59)]
        case .mint:
            return [Color(red: 0.25, green: 0.74, blue: 0.58), Color(red: 0.61, green: 0.89, blue: 0.82)]
        case .sky:
            return [Color(red: 0.27, green: 0.64, blue: 0.88), Color(red: 0.64, green: 0.84, blue: 0.96)]
        case .lemon:
            return [Color(red: 0.85, green: 0.69, blue: 0.20), Color(red: 0.96, green: 0.88, blue: 0.52)]
        case .sakura:
            return [Color(red: 0.91, green: 0.49, blue: 0.65), Color(red: 0.98, green: 0.76, blue: 0.83)]
        case .lavender:
            return [Color(red: 0.61, green: 0.52, blue: 0.86), Color(red: 0.81, green: 0.75, blue: 0.95)]
        case .coral:
            return [Color(red: 0.93, green: 0.47, blue: 0.37), Color(red: 0.98, green: 0.73, blue: 0.61)]
        }
    }

    var primary: Color { colors[0] }
    var secondary: Color { colors[1] }
    var hex: String {
        switch self {
        case .rose: return "#DB6382"
        case .peach: return "#E38F54"
        case .sage: return "#5E9980"
        case .ocean: return "#5C8FC4"
        case .violet: return "#8F78CF"
        case .gold: return "#C49645"
        case .mint: return "#40BD94"
        case .sky: return "#45A3E0"
        case .lemon: return "#D9B034"
        case .sakura: return "#E87DA6"
        case .lavender: return "#9C85DB"
        case .coral: return "#ED7860"
        }
    }
}

struct DayEvent: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var kind: EventKind
    var date: Date
    var color: LumiColor = .rose
    var note: String = ""
    var createdAt: Date = Date()
    var isSample: Bool = false
    var category: LumiEventCategory? = nil
    var entries: [DiaryEntry]? = nil
    var strongReminder: Bool? = nil
    var annual: Bool? = nil
    var customColorHex: String? = nil
    /// Stable identifier of the Event Library template that created this day.
    /// Optional so pre-1.5.21 saved days continue to decode unchanged.
    var templateID: String? = nil
    /// Wall-clock stamp for time-zone stable calendar dates. Optional for
    /// backward-compatible decoding of 1.5.20 and earlier saves.
    var dateStamp: LumiDateStamp? = nil
    /// Fields shared with the cross-platform cloud wire format. Optional so
    /// every existing state.json / backup keeps decoding unchanged.
    var syncID: String? = nil
    var remind: Bool? = nil

    var primaryColor: Color {
        if let hex = customColorHex, let custom = Color(hex: hex) { return custom }
        return color.primary
    }
    var secondaryColor: Color {
        if let hex = customColorHex, let custom = Color(hex: hex) { return custom.opacity(0.58) }
        return color.secondary
    }
    var displayColors: [Color] { [primaryColor, secondaryColor] }
    var colorHex: String { customColorHex ?? color.hex }

    var resolvedCategory: LumiEventCategory {
        category ?? (kind == .anniversary ? .anniversary : .life)
    }

    var isAnnualCountdown: Bool {
        kind == .countdown && (annual == true || (isSample && title.contains("新年")))
    }
}

enum TimerMode: String, Codable, CaseIterable, Identifiable {
    case focus, short, long

    var id: String { rawValue }

    var title: String {
        switch self {
        case .focus: return L10n("专注")
        case .short: return L10n("短休")
        case .long: return L10n("长休")
        }
    }

    var kicker: String {
        switch self {
        case .focus: return L10n("专注时间")
        case .short: return L10n("短暂休息")
        case .long: return L10n("长休时间")
        }
    }

    var startTitle: String {
        switch self {
        case .focus: return L10n("开始专注")
        case .short: return L10n("开始小憩")
        case .long: return L10n("开始长休")
        }
    }

    var resumeTitle: String {
        switch self {
        case .focus: return L10n("继续专注")
        case .short: return L10n("继续小憩")
        case .long: return L10n("继续长休")
        }
    }

    var runningTitle: String { L10n(self == .focus ? "专注中" : "休息中") }
    var idleTitle: String {
        switch self {
        case .focus: return L10n("把心安放在此刻")
        case .short: return L10n("让眼睛和心都歇一歇")
        case .long: return L10n("你值得一段不赶时间的休息")
        }
    }
    var note: String {
        switch self {
        case .focus: return L10n("把注意力，交还给此刻。")
        case .short: return L10n("停一下，也是一种前进。")
        case .long: return L10n("把时间，还给自己。")
        }
    }
    var symbol: String {
        switch self {
        case .focus: return "timer"
        case .short: return "cup.and.saucer.fill"
        case .long: return "leaf.fill"
        }
    }
    var colors: [Color] {
        switch self {
        case .focus: return [Color(red: 0.89, green: 0.43, blue: 0.54), Color(red: 0.95, green: 0.69, blue: 0.61)]
        case .short: return [Color(red: 0.31, green: 0.62, blue: 0.56), Color(red: 0.55, green: 0.79, blue: 0.71)]
        case .long: return [Color(red: 0.42, green: 0.55, blue: 0.82), Color(red: 0.64, green: 0.73, blue: 0.91)]
        }
    }
}

struct TimerState: Codable, Equatable {
    var mode: TimerMode = .focus
    var running: Bool = false
    var endsAt: Date? = nil
    var remaining: TimeInterval = 25 * 60
    var totalDuration: TimeInterval = 25 * 60
    var cycleDone: Int = 0
}

enum LumiAppearance: String, Codable, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: return L10n("跟随系统")
        case .light: return L10n("浅色")
        case .dark: return L10n("深色")
        }
    }
    var symbol: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max.fill"
        case .dark: return "moon.stars.fill"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum LumiFontChoice: String, Codable, CaseIterable, Identifiable {
    case system, rounded, songti, kaiti, yuanti, heiti

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return L10n("系统")
        case .rounded: return L10n("圆润")
        case .songti: return L10n("宋体")
        case .kaiti: return L10n("楷体")
        case .yuanti: return L10n("圆体")
        case .heiti: return L10n("黑体")
        }
    }

    var familyKeyword: String? {
        switch self {
        case .system, .rounded: return nil
        case .songti: return "Songti"
        case .kaiti: return "Kaiti"
        case .yuanti: return "Yuanti"
        case .heiti: return "Heiti"
        }
    }
}

enum LumiChimeStyle: String, Codable, CaseIterable, Identifiable {
    case soft, bright, crisp, deep

    var id: String { rawValue }

    var title: String {
        switch self {
        case .soft: return L10n("柔光")
        case .bright: return L10n("星芒")
        case .crisp: return L10n("清露")
        case .deep: return L10n("钟声")
        }
    }

    var symbol: String {
        switch self {
        case .soft: return "sparkle"
        case .bright: return "sun.max.fill"
        case .crisp: return "drop.fill"
        case .deep: return "bell.fill"
        }
    }

    var systemSoundID: SystemSoundID {
        switch self {
        case .soft: return 1007
        case .bright: return 1015
        case .crisp: return 1009
        case .deep: return 1013
        }
    }
}

enum LumiHotFeed: String, Codable, CaseIterable, Identifiable {
    case weibo, rednote

    var id: String { rawValue }
    var title: String { L10n(self == .weibo ? "微博热搜" : "小红书热点") }
    var symbol: String { self == .weibo ? "flame.fill" : "book.closed.fill" }
}

struct LumiSettings: Codable, Equatable {
    var focusMinutes: Int = 25
    var shortMinutes: Int = 5
    var longMinutes: Int = 15
    var cycles: Int = 4
    var autoNext: Bool = false
    var sound: Bool = true
    var notifications: Bool = true
    var haptics: Bool = true
    var appearance: LumiAppearance = .system
    var hotEnabled: Bool = false
    var accentHex: String? = nil
    var fontChoice: LumiFontChoice? = nil
    var chimeStyle: LumiChimeStyle? = nil
    var hotFeed: LumiHotFeed? = nil
    var language: LumiLanguage? = nil
}

enum LumiLanguage: String, Codable, CaseIterable, Identifiable {
    case zhHans = "zh-Hans"
    case zhHant = "zh-Hant"
    case en

    var id: String { rawValue }
    var title: String {
        switch self {
        case .zhHans: return "简体中文"
        case .zhHant: return "繁體中文"
        case .en: return "English"
        }
    }
    var localeIdentifier: String {
        switch self {
        case .zhHans: return "zh-Hans"
        case .zhHant: return "zh-Hant"
        case .en: return "en"
        }
    }
}

struct OnlineQuote: Codable, Equatable {
    var text: String
    var source: String
    var author: String
    var origin: String = "hitokoto.cn"
    var fetchedAt: Date = Date()
}

struct HotItem: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var url: String
    var hot: Int
}

struct OnlineState: Codable, Equatable {
    var quote: OnlineQuote? = nil
    var hot: [HotItem] = []
    var hotFetchedAt: Date? = nil
    var hotSource: String = ""
    var clockOffset: TimeInterval = 0
    var clockSyncedAt: Date? = nil
    var clockSource: String? = nil
    var clockUncertainty: TimeInterval? = nil
    var clockRoundTrip: TimeInterval? = nil
}

struct DayStat: Codable, Equatable {
    var focusSeconds: Int = 0
    var sessions: Int = 0
}

enum LumiTab: String, Codable, CaseIterable, Identifiable, Hashable {
    case today, days, timeline, tools, focus

    static var allCases: [LumiTab] { [.today, .days, .timeline, .tools, .focus] }

    var id: String { rawValue }
    var title: String {
        switch self {
        case .today: return L10n("今天")
        case .days: return L10n("日子")
        case .timeline: return L10n("时间轴")
        case .tools: return L10n("小工具")
        case .focus: return L10n("专注")
        }
    }
    var symbol: String {
        switch self {
        case .today: return "sun.max"
        case .days: return "calendar"
        case .timeline: return "clock.arrow.circlepath"
        case .tools: return "wrench.and.screwdriver.fill"
        case .focus: return "timer"
        }
    }
}

enum LumiDaysSegment: String, CaseIterable, Identifiable {
    case countdowns
    case anniversaries

    var id: String { rawValue }
    var title: String {
        switch self {
        case .countdowns: return L10n("倒数日")
        case .anniversaries: return L10n("纪念日")
        }
    }
    var symbol: String {
        switch self {
        case .countdowns: return "hourglass"
        case .anniversaries: return "heart.fill"
        }
    }
}

struct AppState: Codable, Equatable {
    var events: [DayEvent] = []
    var timer: TimerState = TimerState()
    var settings: LumiSettings = LumiSettings()
    var stats: [String: DayStat] = [:]
    var quoteShift: Int = 0
    var romanceShift: Int = 0
    var encourageShift: Int = 0
    var featuredEventID: UUID? = nil
    /// Defaults chosen inside the app for the home-screen widgets. Individual
    /// widget instances can still override these from the system widget editor.
    var widgetEventIDs: [UUID]? = nil
    var widgetFeaturedEventID: UUID? = nil
    /// Extra single-day slots for the signature-independent static widgets.
    /// Keys are "2"…"5" (slot 1 uses widgetFeaturedEventID above). Optional so
    /// older state files keep decoding without migration.
    var widgetSlotEventIDs: [String: UUID]? = nil
    var stickyNote: String? = nil
    var online = OnlineState()
    var photoNotes: [String: LumiPhotoNote]? = nil
    /// Optional on purpose: older state.json files do not contain this key,
    /// and Swift's synthesized Decodable requires optional properties for
    /// backward-compatible additions.
    var todos: [LumiTodo]? = nil
    /// Optional so existing state.json / old backups decode unchanged.
    var dailyNotes: [LumiDailyNote]? = nil
    /// Health trackers live in the Tools tab. Optional for the same reason.
    var sleepRecords: [LumiSleepRecord]? = nil
    var gradeRecords: [LumiGradeRecord]? = nil
}

struct ToastMessage: Identifiable, Equatable {
    let id = UUID()
    var text: String
    var symbol: String = "sparkles"
    var isError: Bool = false
}

// MARK: - Moment calculations

enum MomentState {
    case countdown, passed, anniversary, anniversaryToday, anniversaryNotStarted
}

struct Moment {
    var state: MomentState
    var days: Int
    var hours: Int
    var minutes: Int
    var seconds: Int
    var years: Int
    var elapsedDays: Int
    var targetDate: Date
    var sortDate: Date

    var isToday: Bool { state == .anniversaryToday }
    var isPassedCountdown: Bool { state == .passed }
}

enum LumiLogic {
    static let day: TimeInterval = 86_400
    static let hour: TimeInterval = 3_600
    static let minute: TimeInterval = 60

    private static var cachedCalendar = makeCalendar()
    private static var cachedCalendarTimeZone = TimeZone.current

    private static func makeCalendar() -> Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = .current
        return value
    }

    static var calendar: Calendar {
        let zone = TimeZone.current
        if zone != cachedCalendarTimeZone {
            cachedCalendarTimeZone = zone
            cachedCalendar = makeCalendar()
        }
        return cachedCalendar
    }

    /// A one-off countdown becomes a memorial day once its date/time has
    /// actually arrived. The existing date, notes, photos, reminders and
    /// colour stay untouched; only the kind changes. Annual countdowns
    /// (New Year and other repeating dates) keep rolling and stay countdowns.
    @discardableResult
    static func promotePassedCountdowns(in state: inout AppState, at now: Date = Date()) -> [DayEvent] {
        var promoted: [DayEvent] = []
        for index in state.events.indices {
            var event = state.events[index]
            guard event.kind == .countdown, !event.isAnnualCountdown else { continue }
            guard moment(for: event, at: now).state == .passed else { continue }
            event.kind = .anniversary
            event.annual = false
            state.events[index] = event
            promoted.append(event)
        }
        return promoted
    }

    static func moment(for event: DayEvent, at now: Date) -> Moment {
        let cal = calendar
        let target = event.date
        if event.kind == .countdown {
            if event.isAnnualCountdown {
                let month = cal.component(.month, from: target)
                let day = cal.component(.day, from: target)
                let hour = cal.component(.hour, from: target)
                let minute = cal.component(.minute, from: target)
                let startYear = cal.component(.year, from: now)
                for year in startYear...(startYear + 1) {
                    let first = cal.date(from: DateComponents(year: year, month: month, day: 1)) ?? target
                    let range = cal.range(of: .day, in: .month, for: first)
                    let safeDay = min(day, range?.count ?? day)
                    if let candidate = cal.date(from: DateComponents(year: year, month: month, day: safeDay, hour: hour, minute: minute)),
                       candidate > now || cal.isDate(candidate, inSameDayAs: now) {
                        // The annual date owns the whole calendar day. Do not
                        // roll to next year one second after its stored time.
                        return parts(state: .countdown, diff: max(0, candidate.timeIntervalSince(now)), target: candidate, sort: candidate, years: 0, elapsed: 0, now: now)
                    }
                }
            }
            let diff = target.timeIntervalSince(now)
            if diff > 0 {
                return parts(state: .countdown, diff: diff, target: target, sort: target, years: 0, elapsed: 0, now: now)
            }
            let elapsed = max(0, -diff)
            let elapsedDays = max(0, cal.dateComponents([.day], from: cal.startOfDay(for: target), to: cal.startOfDay(for: now)).day ?? 0)
            return parts(state: .passed, diff: elapsed, target: target, sort: target, years: 0, elapsed: elapsedDays, now: now)
        }

        // An anniversary that starts today is already "today" all day, even
        // when its saved hour is later than the current time.
        if cal.isDate(target, inSameDayAs: now) {
            return Moment(state: .anniversaryToday, days: 0, hours: 0, minutes: 0, seconds: 0, years: 0, elapsedDays: 0, targetDate: target, sortDate: now)
        }

        if target > now {
            let diff = target.timeIntervalSince(now)
            return parts(state: .anniversaryNotStarted, diff: diff, target: target, sort: target, years: 0, elapsed: -1, now: now)
        }

        let startYear = cal.component(.year, from: target)
        let nowYear = cal.component(.year, from: now)
        let startMonth = cal.component(.month, from: target)
        let startDay = cal.component(.day, from: target)
        let startHour = cal.component(.hour, from: target)
        let startMinute = cal.component(.minute, from: target)
        let elapsedDays = max(0, cal.dateComponents([.day], from: cal.startOfDay(for: target), to: cal.startOfDay(for: now)).day ?? 0)

        func anniversary(in year: Int) -> Date {
            let first = cal.date(from: DateComponents(year: year, month: startMonth, day: 1)) ?? target
            let range = cal.range(of: .day, in: .month, for: first)
            let day = min(startDay, range?.count ?? startDay)
            return cal.date(from: DateComponents(year: year, month: startMonth, day: day, hour: startHour, minute: startMinute)) ?? target
        }

        var state: MomentState = .anniversary
        var years = 0
        var next: Date?
        for year in nowYear...(nowYear + 1) where year >= startYear {
            let candidate = anniversary(in: year)
            if cal.isDate(candidate, inSameDayAs: now) {
                state = .anniversaryToday
                years = year - startYear
                next = candidate
                break
            }
            if candidate > now {
                state = .anniversary
                years = year - startYear
                next = candidate
                break
            }
        }
        if next == nil {
            let year = nowYear + 1
            next = anniversary(in: year)
            years = year - startYear
            state = .anniversary
        }
        let nextDate = next ?? target
        if state == .anniversaryToday {
            return Moment(state: .anniversaryToday, days: 0, hours: 0, minutes: 0, seconds: 0, years: years, elapsedDays: elapsedDays, targetDate: nextDate, sortDate: now)
        }
        let diff = max(0, nextDate.timeIntervalSince(now))
        return parts(state: state, diff: diff, target: nextDate, sort: nextDate, years: years, elapsed: elapsedDays, now: now)
    }

    private static func parts(state: MomentState, diff: TimeInterval, target: Date, sort: Date, years: Int, elapsed: Int, now: Date) -> Moment {
        let days = Int(diff / day)
        let hours = Int((diff.truncatingRemainder(dividingBy: day)) / hour)
        let minutes = Int((diff.truncatingRemainder(dividingBy: hour)) / minute)
        let seconds = Int(diff.truncatingRemainder(dividingBy: minute))
        return Moment(state: state, days: days, hours: hours, minutes: minutes, seconds: seconds, years: years, elapsedDays: elapsed, targetDate: target, sortDate: sort)
    }

    static func duration(for mode: TimerMode, settings: LumiSettings) -> TimeInterval {
        switch mode {
        case .focus: return TimeInterval(settings.focusMinutes * 60)
        case .short: return TimeInterval(settings.shortMinutes * 60)
        case .long: return TimeInterval(settings.longMinutes * 60)
        }
    }

    static func remaining(timer: TimerState, settings: LumiSettings, at now: Date) -> TimeInterval {
        let total = timer.totalDuration > 0 ? timer.totalDuration : duration(for: timer.mode, settings: settings)
        if timer.running, let end = timer.endsAt {
            return min(total, max(0, end.timeIntervalSince(now)))
        }
        return min(total, max(0, timer.remaining))
    }

    static func nextMode(after mode: TimerMode, cycleDone: Int, cycles: Int) -> TimerMode {
        if mode == .focus { return cycleDone + 1 >= cycles ? .long : .short }
        return .focus
    }

    static func clockString(_ interval: TimeInterval) -> String {
        let total = max(0, Int(ceil(interval)))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    static func hmString(_ date: Date) -> String {
        let cal = calendar
        return String(format: "%02d:%02d", cal.component(.hour, from: date), cal.component(.minute, from: date))
    }

    static func hmsString(_ date: Date) -> String {
        let cal = calendar
        return String(format: "%02d:%02d:%02d", cal.component(.hour, from: date), cal.component(.minute, from: date), cal.component(.second, from: date))
    }

    static func dateKey(_ date: Date) -> String {
        let cal = calendar
        return String(format: "%04d-%02d-%02d", cal.component(.year, from: date), cal.component(.month, from: date), cal.component(.day, from: date))
    }

    static func weekday(_ date: Date) -> String {
        if LumiLocalization.current == .en {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US")
            formatter.dateFormat = "EEEE"
            return formatter.string(from: date)
        }
        let names = ["日", "一", "二", "三", "四", "五", "六"]
        return "星期" + names[calendar.component(.weekday, from: date) - 1]
    }

    static func shortWeekday(_ date: Date) -> String {
        if LumiLocalization.current == .en {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US")
            formatter.dateFormat = "EEE"
            return formatter.string(from: date)
        }
        return String(weekday(date).dropFirst(2))
    }

    static func cnDate(_ date: Date, includeYear: Bool = true, includeWeekday: Bool = false) -> String {
        if LumiLocalization.current == .en {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US")
            formatter.dateFormat = includeYear ? "MMM d, yyyy" : "MMM d"
            var text = formatter.string(from: date)
            if includeWeekday {
                formatter.dateFormat = "EEEE"
                text += " · " + formatter.string(from: date)
            }
            return text
        }
        let cal = calendar
        var text = ""
        if includeYear { text += "\(cal.component(.year, from: date))年" }
        text += "\(cal.component(.month, from: date))月\(cal.component(.day, from: date))日"
        if includeWeekday { text += " · \(weekday(date))" }
        return text
    }

    static func cnDateTime(_ date: Date) -> String {
        let cal = calendar
        let hour = cal.component(.hour, from: date)
        let minute = cal.component(.minute, from: date)
        if hour == 0 && minute == 0 { return cnDate(date, includeYear: true, includeWeekday: true) }
        return cnDate(date, includeYear: true, includeWeekday: true) + String(format: " %02d:%02d", hour, minute)
    }

    static func localizedDate(_ date: Date, style: DateFormatter.Style = .medium) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: LumiLocalization.current.localeIdentifier)
        formatter.dateStyle = style
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    static func localizedDateTime(
        _ date: Date,
        dateStyle: DateFormatter.Style = .medium,
        timeStyle: DateFormatter.Style = .short
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: LumiLocalization.current.localeIdentifier)
        formatter.dateStyle = dateStyle
        formatter.timeStyle = timeStyle
        return formatter.string(from: date)
    }

    static func hotCount(_ value: Int) -> String {
        if LumiLocalization.current == .en {
            if value >= 1_000_000 {
                return String(format: "%.1f", Double(value) / 1_000_000).replacingOccurrences(of: ".0", with: "") + "M"
            }
            if value >= 1_000 {
                return String(format: "%.1f", Double(value) / 1_000).replacingOccurrences(of: ".0", with: "") + "K"
            }
            return value > 0 ? String(value) : ""
        }
        if value >= 100_000_000 { return String(format: "%.1f", Double(value) / 100_000_000).replacingOccurrences(of: ".0", with: "") + "亿" }
        if value >= 10_000 { return String(format: "%.1f", Double(value) / 10_000).replacingOccurrences(of: ".0", with: "") + "万" }
        return value > 0 ? String(value) : ""
    }

    static func greeting(_ date: Date) -> String {
        let hour = calendar.component(.hour, from: date)
        if hour < 5 { return L10n("夜深了") }
        if hour < 11 { return L10n("早上好") }
        if hour < 13 { return L10n("中午好") }
        if hour < 18 { return L10n("下午好") }
        return L10n("晚上好")
    }

    static func dayOfYear(_ date: Date) -> Int {
        calendar.ordinality(of: .day, in: .year, for: date) ?? 1
    }

    static func quote(at date: Date, shift: Int) -> String {
        L10n(LumiCopy.quotes[positiveMod(dayOfYear(date) + shift, LumiCopy.quotes.count)])
    }

    static func romance(at date: Date, shift: Int) -> String {
        L10n(LumiCopy.romances[positiveMod(dayOfYear(date) + shift, LumiCopy.romances.count)])
    }

    static func encouragement(at date: Date, shift: Int) -> String {
        let bucket = Int(date.timeIntervalSince1970 / 16)
        return L10n(LumiCopy.encouragements[positiveMod(bucket + shift, LumiCopy.encouragements.count)])
    }

    static func editorial(at date: Date, shift: Int) -> String {
        L10n(LumiCopy.editorials[positiveMod(dayOfYear(date) + shift, LumiCopy.editorials.count)])
    }

    static func positiveMod(_ value: Int, _ length: Int) -> Int {
        guard length > 0 else { return 0 }
        let result = value % length
        return result >= 0 ? result : result + length
    }

    static func sampleState(now: Date = Date()) -> AppState {
        let cal = calendar
        let year = cal.component(.year, from: now)
        let nextNewYear = (cal.date(from: DateComponents(year: year, month: 1, day: 1)) ?? now) > now ? year : year + 1
        let newYearDate = cal.date(from: DateComponents(year: nextNewYear, month: 1, day: 1)) ?? now
        let thisMay = cal.date(from: DateComponents(year: year, month: 5, day: 20)) ?? now
        let anniversaryYear = thisMay > now ? year - 1 : year
        let anniversaryDate = cal.date(from: DateComponents(year: anniversaryYear, month: 5, day: 20)) ?? now

        let newYearTitle = LumiLocalization.current == .en ? "New Year \(nextNewYear)" : "\(nextNewYear) · 新年"
        var newYear = DayEvent(title: newYearTitle, kind: .countdown, date: newYearDate, color: .rose, note: L10n("把新的愿望，写进新的一年。"), isSample: true)
        newYear.annual = true
        let meet = DayEvent(title: L10n("与美好相遇"), kind: .anniversary, date: anniversaryDate, color: .peach, note: L10n("从这一天开始，把日子过成喜欢的样子。"), isSample: true)
        var state = AppState()
        state.events = [newYear, meet]
        return state
    }
}

// MARK: - Copy

enum LumiCopy {
    static let quotes: [String] = [
        "愿所有期待，都如期而至。",
        "日子是重复的，但每一次心动都是新的。",
        "慢一点，和喜欢的一切待久一点。",
        "把今天过好，就是对明天最温柔的交代。",
        "幸福不必轰轰烈烈，它可以是刚好有人懂你。",
        "愿你的每一个明天，都比今天更喜欢自己一点。",
        "有些日子因为被记住，所以有了光。",
        "最好的人间，是有人等你，有梦可追。",
        "时间会带走很多，也会把真心留下。",
        "不必追赶日落，你本身就在发光。",
        "所有的久别重逢，都是时间写下的温柔伏笔。",
        "把平凡的日子过成诗，把一餐一饭过成浪漫。",
        "愿我们都有大大小小的期待，也有一一兑现的勇气。",
        "世间欢喜，多半藏在认真生活的小事里。",
        "把想见的人放进日历，把想做的事放进今天。",
        "喜欢是乍见之欢，爱是久处不厌。",
        "慢慢来，好戏都在烟火里。",
        "有些温柔，不用说出来，时间会替我们记得。",
        "长大以后才懂，平平安安就是最浪漫的祝福。",
        "每一个普通的今天，都是未来回不去的昨天。",
        "愿你成为自己的太阳，也遇见愿意为你点灯的人。",
        "岁月漫长，然而值得等待。",
        "最好的纪念，是把此刻过得认真。",
        "让心有期待，让爱有归处。",
    ]

    static let romances: [String] = [
        "给想念的人写一张手写便签，夹在对方会翻开的那一页。",
        "一起去菜市场挑一束当季的花，回家插进最普通的玻璃杯。",
        "今晚早点关灯，一起看一部看过很多遍的老电影。",
        "为重要的人做一份早餐，把煎蛋做成一颗歪歪扭扭的心。",
        "散步时不带耳机，走到路灯亮起来再回家。",
        "拍一张合照，洗出来，贴在每天都会经过的角落。",
        "录一段一分钟的语音，说说今天最想感谢对方的一件小事。",
        "给未来的自己写一封信，约好一年后的今天再打开。",
        "下雨的时候，共撑一把伞，故意走慢一点。",
        "一起去坐一次没坐过的公交，在陌生的站下车吃碗热汤面。",
        "在便利贴上写三个约定，贴在每天都会看见的地方。",
        "为对方读一首诗，或者各自分享今天最喜欢的一句话。",
        "周末去做一件两个人都没做过的小事。",
        "把手机调成静音，认真吃一顿不被打扰的晚饭。",
        "送一份不贵重的小礼物，理由只写「今天也很喜欢你」。",
        "一起整理旧照片，把最舍不得忘记的那张放在床头。",
        "给对方留一瓶温热的牛奶，附上一张画着太阳的小纸条。",
        "今晚一起抬头看看月亮，哪怕只站两分钟。",
        "为重要的人准备一次不赶时间的约会，地点由对方决定。",
        "给今天的自己买一朵花，谢谢自己认真生活到现在。",
        "在窗边放一首喜欢的歌，什么都不做，只听完整首。",
        "把一句没说出口的谢谢，认真地说给那个人听。",
    ]

    static let encouragements: [String] = [
        "你已经做得很好了，别忘了为自己鼓掌。",
        "慢一点没关系，你正在成为更喜欢的自己。",
        "认真生活的你，本身就很了不起。",
        "不必一下子照亮远方，先把手边的小事做好。",
        "累了就靠一靠，世界不会因为你歇一会儿就把你落下。",
        "那些不起眼的坚持，正在悄悄把你带向更好的地方。",
        "先完成，再完美。向前走一步，就已经很酷。",
        "愿你眼里有光，心里有底，脚下有路。",
        "不用和谁比较，你有自己的花期。",
        "此刻的你，已经足够值得被温柔对待。",
        "如果今天很难，那就先好好呼吸，再好好吃饭。",
        "慢慢来，也是一种了不起的勇敢。",
        "你不必每时每刻都闪闪发光，偶尔当一颗安静的小星星也很好。",
        "把心放稳，把事做好，其他的交给时间。",
        "别急着否定自己，你只是还在路上。",
        "你不是不够好，你只是在成长。",
        "把注意力放回自己身上，今天只和昨天的你比。",
        "每一次认真，都不会白费。",
        "允许自己休息，也是认真生活的一部分。",
        "你已经走了很远，回头看看，会为自己骄傲的。",
        "想做的事，今天先做五分钟也很好。",
        "世界很大，先照顾好眼前这一方小天地。",
        "愿你被这个世界温柔以待，也始终有底气做自己。",
        "慢一点，稳一点，你终会抵达。",
        "今天也请好好吃饭，好好睡觉，好好喜欢自己。",
        "你不需要证明什么，你的存在本身就很好。",
        "把今天过好，明天自然会来敲门。",
        "感到迷茫的时候，就先点亮离你最近的那盏灯。",
    ]

    /// A slower, more editorial voice used above the Xiaohongshu feed. Kept
    /// separate from the short "微光" card so the two never feel repetitive.
    static let editorials: [String] = [
        "不必把自己折叠成别人喜欢的样子。舒展一点，你的光才有地方落下来。",
        "把期待放回自己身上。你认真生活的每一天，都在替未来铺一条亮着的路。",
        "慢不是落后，是你终于愿意听一听自己的节奏。",
        "别急着向世界证明什么。把今天过得笃定，答案会自己走过来。",
        "真正的松弛，不是什么都不做，而是知道什么值得全力以赴。",
        "你可以一边笨拙地向前，一边认真地喜欢现在的自己。",
        "生活不是等待暴风雨过去，而是学会在雨里认出自己的轮廓。",
        "把能量留给让你眼睛发亮的事，把时间留给会回应你的人。",
        "你身上最好的部分，正在被那些你认真坚持的小事慢慢照亮。",
        "愿你有往前走的勇气，也有停下来抱抱自己的温柔。",
    ]
}
