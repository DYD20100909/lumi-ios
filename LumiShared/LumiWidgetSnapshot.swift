import Foundation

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

    var isAnniversary: Bool { kind == "anniversary" }
}

struct LumiWidgetFocusState: Codable, Equatable {
    var running: Bool
    var modeTitle: String
    var endsAt: Date?
    var remainingSeconds: Int
    var todaySessions: Int
    var todayFocusMinutes: Int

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
        defaultEventID: String? = nil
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

    /// True when the signed app actually has the App Group container. The
    /// Settings guide uses this for an honest one-line sync status instead of
    /// promising data that a stripping signer has removed.
    static var isSharedContainerAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: suiteName) != nil
    }

    @discardableResult
    static func save(_ snapshot: LumiWidgetSnapshot) -> Bool {
        guard let defaults = UserDefaults(suiteName: suiteName),
              let data = try? JSONEncoder().encode(snapshot) else { return false }
        defaults.set(data, forKey: snapshotKey)
        // UserDefaults normally flushes on its own schedule. WidgetKit can ask
        // for a timeline immediately after reloadAllTimelines, so force the
        // shared suite out before returning.
        defaults.synchronize()
        return true
    }

    static func load() -> LumiWidgetSnapshot {
        guard let defaults = UserDefaults(suiteName: suiteName),
              let data = defaults.data(forKey: snapshotKey),
              let snapshot = try? JSONDecoder().decode(LumiWidgetSnapshot.self, from: data) else {
            return .fallback
        }
        return snapshot
    }
}
