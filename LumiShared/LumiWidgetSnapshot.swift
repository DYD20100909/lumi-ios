import Foundation
import Security
import UIKit

/// A compact, read-only copy of one user day that the widget extension can
/// render without opening (or needing access to) the app's private database.
struct LumiWidgetEvent: Codable, Identifiable, Equatable, Hashable {
    let id: String
    var title: String
    var targetDate: Date
    var kind: String
    var colorHex: String
    var note: String
    /// The original day the user saved. For an anniversary this is the first
    /// day, so the widget can count how long it has been recorded. For a
    /// countdown this is the target itself (same as targetDate for a one-off).
    /// Optional so older shared snapshots still decode.
    var startDate: Date? = nil
    /// Whether a countdown repeats every year. Optional for backwards
    /// compatibility; when true the widget rolls the day forward itself
    /// instead of becoming "passed" until the app is opened again.
    var annual: Bool? = nil

    var isAnniversary: Bool { kind == "anniversary" }
}

struct LumiWidgetFocusState: Codable, Equatable {
    var running: Bool
    var modeTitle: String
    var endsAt: Date?
    var remainingSeconds: Int
    var todaySessions: Int
    var todayFocusMinutes: Int
    /// A paused round is neither running nor idle. Optional so snapshots
    /// written by 1.5.23 and earlier still decode.
    var paused: Bool? = nil

    static let idle = LumiWidgetFocusState(
        running: false,
        modeTitle: "专注",
        endsAt: nil,
        remainingSeconds: 25 * 60,
        todaySessions: 0,
        todayFocusMinutes: 0
    )
}

struct LumiWidgetSnapshot: Codable, Equatable {
    var title: String
    var targetDate: Date
    var isAnniversary: Bool
    var accentHex: String
    var updatedAt: Date
    var events: [LumiWidgetEvent]?
    var focus: LumiWidgetFocusState?
    var stickyNote: String?
    var language: String?
    /// Default days chosen in the app for new / unconfigured widget instances.
    var pinnedEventIDs: [String]?
    var defaultEventID: String?
    /// Extra in-app chosen days for the static per-slot widgets. Optional for
    /// reading snapshots written before those widgets existed.
    var slotEventIDs: [String: String]?

    init(
        title: String,
        targetDate: Date,
        isAnniversary: Bool,
        accentHex: String,
        updatedAt: Date,
        events: [LumiWidgetEvent]? = nil,
        focus: LumiWidgetFocusState? = nil,
        stickyNote: String? = nil,
        language: String? = nil,
        pinnedEventIDs: [String]? = nil,
        defaultEventID: String? = nil,
        slotEventIDs: [String: String]? = nil
    ) {
        self.title = title
        self.targetDate = targetDate
        self.isAnniversary = isAnniversary
        self.accentHex = accentHex
        self.updatedAt = updatedAt
        self.events = events
        self.focus = focus
        self.stickyNote = stickyNote
        self.language = language
        self.pinnedEventIDs = pinnedEventIDs
        self.defaultEventID = defaultEventID
        self.slotEventIDs = slotEventIDs
    }

    var allEvents: [LumiWidgetEvent] {
        let saved = events ?? []
        if !saved.isEmpty { return saved }
        return [
            LumiWidgetEvent(
                id: "fallback-primary",
                title: title,
                targetDate: targetDate,
                kind: isAnniversary ? "anniversary" : "countdown",
                colorHex: accentHex,
                note: ""
            )
        ]
    }

    /// The ordered in-app selection for the multi-day widget. Empty selection
    /// falls back to the chronological list exactly like before.
    var preferredEvents: [LumiWidgetEvent] {
        let all = allEvents
        let picked = (pinnedEventIDs ?? []).compactMap { identifier in
            all.first(where: { $0.id == identifier })
        }
        return picked.isEmpty ? all : picked
    }

    var primaryEvent: LumiWidgetEvent {
        if let defaultEventID, let picked = allEvents.first(where: { $0.id == defaultEventID }) {
            return picked
        }
        if let first = events?.first { return first }
        return allEvents[0]
    }

    static let fallback = LumiWidgetSnapshot(
        title: "拾光 Lumi",
        targetDate: Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date(),
        isAnniversary: false,
        accentHex: "#DB6382",
        updatedAt: Date(),
        events: [],
        focus: .idle
    )
}

enum LumiWidgetStore {
    static let suiteName = "group.com.lumi.moments"
    static let snapshotKey = "lumi.widget.snapshot"
    /// A named pasteboard is team-scoped (not the user's general clipboard)
    /// and needs no paid App Group. It is the fallback transport for personal-
    /// team re-signs: the app and its widget extension share the same Team ID,
    /// so both can read this small encoded snapshot while they cannot share a
    /// UserDefaults suite.
    private static let bridgeName = UIPasteboard.Name(rawValue: "com.lumi.moments.widget.bridge.v1")
    /// Keychain Sharing is available to free personal teams too. Sideloadly's
    /// free profile grants the wildcard `TEAMID.*` keychain access group to
    /// both the app and its widget extension, so they can share one keychain
    /// group even though an App Group container was not registered.
    private static let keychainService = "com.lumi.moments.widget.snapshot.v1"
    private static let keychainAccount = "snapshot"
    private static let identityProbeService = "com.lumi.moments.widget.identity.v1"
    private static let identityProbeAccount = "default-access-group"

    /// True when the signed app actually has the App Group container. The
    /// Settings guide uses this for an honest one-line sync status instead of
    /// promising data that a stripping signer has removed.
    static var isSharedContainerAvailable: Bool {
        !availableAppGroups.isEmpty
    }

    /// The original App Group is only available for the properly provisioned
    /// team. 全能签 / enterprise re-signers replace it with their own random
    /// `group.…` list in `com.apple.security.application-groups`. Read the
    /// signed target's actual entitlement so the host app and widget can use
    /// the same surviving group instead of hard-coding one that was stripped.
    /// Swift on iOS does not expose SecTaskCopyValueForEntitlement, so read
    /// the signed target's embedded provisioning profile directly. It is a
    /// CMS envelope containing the same XML plist that Xcode used to stamp
    /// the app and its extension. Both targets read their own profile, so if
    /// a re-signer gave them the same random App Group it is found here.
    private static let signedEntitlements: [String: Any] = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), options: .backwards),
              start.lowerBound < end.lowerBound,
              let plist = (try? PropertyListSerialization.propertyList(
                from: Data(data[start.lowerBound..<end.upperBound]),
                options: [],
                format: nil
              )) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any] else { return [:] }
        return entitlements
    }()

    private static func signedEntitlementArray(_ key: String) -> [String] {
        signedEntitlements[key] as? [String] ?? []
    }

    private static let entitledAppGroups: [String] = {
        var values = [suiteName] + signedEntitlementArray("com.apple.security.application-groups")
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }()

    private static let availableAppGroups: [String] = {
        entitledAppGroups.filter {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil
        }
    }()

    private static let entitledKeychainGroups: [String] = {
        signedEntitlementArray("keychain-access-groups").filter { $0 != "com.apple.token" }
    }()

    private static func bridgePasteboard(create: Bool) -> UIPasteboard? {
        UIPasteboard(name: bridgeName, create: create)
    }

    /// Read the keychain group iOS already chose for this signed target without
    /// hard-coding the user's Apple account. Adding a tiny item without an
    /// explicit group and then reading its attributes returns the profile's
    /// first keychain group (for example `A5XW97VAV9.*` or
    /// `A5XW97VAV9.com.lumi.moments...`), which is shared by the app and the
    /// embedded widget extension.
    private static func defaultKeychainAccessGroup() -> String? {
        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword as String,
            kSecAttrService as String: identityProbeService,
            kSecAttrAccount as String: identityProbeAccount,
            kSecValueData as String: Data("1".utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String,
        ]
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess || addStatus == errSecDuplicateItem else { return nil }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword as String,
            kSecAttrService as String: identityProbeService,
            kSecAttrAccount as String: identityProbeAccount,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let attributes = item as? [String: Any],
              let group = attributes[kSecAttrAccessGroup as String] as? String,
              !group.isEmpty else { return nil }
        return group
    }

    /// Use the group iOS already selected for this signed target (Sideloadly's
    /// free profile exposes the literal wildcard `TEAMID.*`). Both targets are
    /// entitled to that same group. A made-up subgroup such as
    /// `TEAMID.foo.shared` is NOT covered by `TEAMID.*` in securityd and fails
    /// with errSecMissingEntitlement (-34018).
    private static let cachedSharedKeychainAccessGroup: String? = {
        defaultKeychainAccessGroup()
    }()

    /// Try the group iOS chose for a default item plus every wildcard/group
    /// actually granted by the current signature. A re-signer can make the
    /// app and its widget pick different concrete defaults; writing/reading all
    /// granted candidates lets them still find the same item.
    private static let sharedKeychainGroupCandidates: [String] = {
        var values: [String] = []
        if let cachedSharedKeychainAccessGroup { values.append(cachedSharedKeychainAccessGroup) }
        values.append(contentsOf: entitledKeychainGroups)
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }()

    static var sharedKeychainAccessGroup: String? { cachedSharedKeychainAccessGroup }

    private static func keychainSnapshot() -> LumiWidgetSnapshot? {
        var newest: LumiWidgetSnapshot?
        for group in sharedKeychainGroupCandidates {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword as String,
                kSecAttrService as String: keychainService,
                kSecAttrAccount as String: keychainAccount,
                kSecAttrAccessGroup as String: group,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne,
            ]
            var item: CFTypeRef?
            guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
                  let data = item as? Data,
                  let snapshot = try? JSONDecoder().decode(LumiWidgetSnapshot.self, from: data) else { continue }
            if newest == nil || snapshot.updatedAt > newest!.updatedAt { newest = snapshot }
        }
        return newest
    }

    private static func saveToSharedKeychain(_ data: Data) -> Bool {
        var saved = false
        for group in sharedKeychainGroupCandidates {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword as String,
                kSecAttrService as String: keychainService,
                kSecAttrAccount as String: keychainAccount,
                kSecAttrAccessGroup as String: group,
            ]
            let changes: [String: Any] = [
                kSecValueData as String: data,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String,
            ]
            let updated = SecItemUpdate(query as CFDictionary, changes as CFDictionary)
            if updated == errSecSuccess { saved = true; continue }
            if updated == errSecItemNotFound {
                var add = query
                add.merge(changes) { _, new in new }
                if SecItemAdd(add as CFDictionary, nil) == errSecSuccess { saved = true }
            }
        }
        return saved
    }

    private static func appGroupSnapshot() -> LumiWidgetSnapshot? {
        var newest: LumiWidgetSnapshot?
        for group in availableAppGroups {
            guard let defaults = UserDefaults(suiteName: group),
                  let data = defaults.data(forKey: snapshotKey),
                  let snapshot = try? JSONDecoder().decode(LumiWidgetSnapshot.self, from: data) else { continue }
            if newest == nil || snapshot.updatedAt > newest!.updatedAt { newest = snapshot }
        }
        return newest
    }

    private static func pasteboardSnapshot() -> LumiWidgetSnapshot? {
        guard let board = bridgePasteboard(create: false),
              let raw = board.string,
              let data = Data(base64Encoded: raw) else { return nil }
        return try? JSONDecoder().decode(LumiWidgetSnapshot.self, from: data)
    }

    /// The newest readable snapshot across every transport. Preferring the
    /// newest snapshot prevents a stale named pasteboard (left over from an
    /// older personal-team install) from hiding the new shared-keychain copy.
    private static func storedSnapshot() -> LumiWidgetSnapshot? {
        let appGroup = appGroupSnapshot()
        let keychain = keychainSnapshot()
        let pasteboard = pasteboardSnapshot()
        NSLog("LumiWidgetStore: appGroup=%d keychain=%d pasteboard=%d shared=%d groups=%ld keychainGroups=%ld", appGroup != nil ? 1 : 0, keychain != nil ? 1 : 0, pasteboard != nil ? 1 : 0, isSharedContainerAvailable ? 1 : 0, availableAppGroups.count, sharedKeychainGroupCandidates.count)
        let candidates = [appGroup, keychain, pasteboard].compactMap { $0 }
        return candidates.max { lhs, rhs in lhs.updatedAt < rhs.updatedAt }
    }

    /// True only once a snapshot is really readable through a cross-process
    /// transport (App Group or shared keychain). A named pasteboard can be
    /// written and read inside the app process even when the widget extension
    /// cannot see it, so it must not make the status look connected.
    static var transportReady: Bool {
        appGroupSnapshot() != nil || keychainSnapshot() != nil
    }

    @discardableResult
    static func save(_ snapshot: LumiWidgetSnapshot) -> Bool {
        guard let data = try? JSONEncoder().encode(snapshot) else { return false }
        var saved = false
        for group in availableAppGroups {
            if let defaults = UserDefaults(suiteName: group) {
                defaults.set(data, forKey: snapshotKey)
                // UserDefaults normally flushes on its own schedule. WidgetKit
                // can ask for a timeline immediately after reloadAllTimelines,
                // so force the shared suite out before returning.
                defaults.synchronize()
                saved = true
            }
        }
        // Keychain Sharing works for free personal teams (the profile carries
        // the TEAMID.* wildcard group) and survives widget-extension eviction.
        // Write it after the App Group so a paid-team signature still prefers
        // the proper container, while a free Team gets a real shared copy.
        if saveToSharedKeychain(data) {
            saved = true
        }
        // Mirror into the team-scoped named pasteboard. This is intentionally
        // a different pasteboard from UIPasteboard.general: it never touches
        // the user's clipboard or shows a paste prompt. Persistent named
        // pasteboards are deprecated but remain the only working transport
        // for a free personal-team signature that strips App Groups.
        if let board = bridgePasteboard(create: true) {
            board.setPersistent(true)
            board.string = data.base64EncodedString()
            saved = true
        }
        return saved
    }

    static func load() -> LumiWidgetSnapshot {
        storedSnapshot() ?? .fallback
    }
}
