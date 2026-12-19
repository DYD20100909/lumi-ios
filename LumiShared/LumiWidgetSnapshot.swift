import Foundation

struct LumiWidgetSnapshot: Codable, Equatable {
    var title: String
    var targetDate: Date
    var isAnniversary: Bool
    var accentHex: String
    var updatedAt: Date

    static let fallback = LumiWidgetSnapshot(
        title: "拾光 Lumi",
        targetDate: Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date(),
        isAnniversary: false,
        accentHex: "#DB6382",
        updatedAt: Date()
    )
}

enum LumiWidgetStore {
    static let suiteName = "group.com.lumi.moments"
    static let snapshotKey = "lumi.widget.snapshot"

    static func save(_ snapshot: LumiWidgetSnapshot) {
        guard let defaults = UserDefaults(suiteName: suiteName),
              let data = try? JSONEncoder().encode(snapshot) else { return }
        defaults.set(data, forKey: snapshotKey)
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
