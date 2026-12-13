import SwiftUI

@main
struct PlaneChatApp: App {
    @StateObject private var model = AppModel()
    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(model)
        }
        #if os(macOS)
        // Content min size comes from RootView (680x520); open at a
        // comfortable chat size, freely resizable above that.
        .windowResizability(.contentMinSize)
        .defaultSize(width: 920, height: 640)
        #endif
    }
}
