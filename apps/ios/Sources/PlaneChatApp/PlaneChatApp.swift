import SwiftUI

@main
struct PlaneChatApp: App {
    @StateObject private var model = AppModel()
    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(model)
        }
        #if os(macOS)
        .windowResizability(.contentMinSize)
        #endif
    }
}
