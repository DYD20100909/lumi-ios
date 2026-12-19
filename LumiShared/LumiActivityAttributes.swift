import ActivityKit
import Foundation

struct LumiActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var modeTitle: String
        var endsAt: Date
        var paused: Bool
        var progress: Double
        var cycleText: String
        /// Optional metadata lets the extension localize the running activity
        /// into the language chosen in the app instead of persisting Chinese.
        var language: String? = nil
        var mode: String? = nil
        var cycleDone: Int? = nil
        var cycles: Int? = nil
    }

    var appName: String
}
