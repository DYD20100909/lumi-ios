import SwiftUI

@main
struct LumiApp: App {
    @StateObject private var store = LumiStore()
    @StateObject private var scrollMemory = LumiScrollMemory()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(scrollMemory)
                .environmentObject(store.clock)
        }
    }
}
