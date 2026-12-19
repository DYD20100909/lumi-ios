import ActivityKit
import Foundation

struct LumiActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var modeTitle: String
        var endsAt: Date
        var paused: Bool
        var progress: Double
        var cycleText: String
    }

    var appName: String
}
