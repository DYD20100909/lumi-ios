import SwiftUI

/// Publishes the once-a-second clock on its own object so a ticking second
/// does not invalidate every view that observes the app-wide LumiStore.
/// Only small time-dependent leaves subscribe to this object.
@MainActor
final class LumiClock: ObservableObject {
    @Published var now: Date = Date()
    /// A Settings sheet covers the interface. Publishing this on the clock
    /// (instead of LumiStore) confines the update to the small set of clock
    /// leaves, keeping the sheet's presentation animation smooth.
    @Published var isCovered = false
}

private struct LumiTabActiveKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    /// False inside a cached tab that is not currently visible. Animated or
    /// display-linked leaves read this to pause work they would otherwise keep
    /// doing behind another tab or behind Settings.
    var lumiTabActive: Bool {
        get { self[LumiTabActiveKey.self] }
        set { self[LumiTabActiveKey.self] = newValue }
    }
}
