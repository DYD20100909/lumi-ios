import SwiftUI

/// Publishes the once-a-second clock on its own object so a ticking second
/// does not invalidate every view that observes the app-wide LumiStore.
/// Only small time-dependent leaves subscribe to this object.
@MainActor
final class LumiClock: ObservableObject {
    @Published var now: Date = Date()
}
