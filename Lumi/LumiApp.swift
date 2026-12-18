import SwiftUI

@main
struct LumiApp: App {
    @StateObject private var store = LumiStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
        }
    }
}
