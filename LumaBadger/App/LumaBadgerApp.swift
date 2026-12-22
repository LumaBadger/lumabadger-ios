import SwiftUI
import LumaBadgerUI

@main
struct LumaBadgerApp: App {
    @UIApplicationDelegateAdaptor(LumaBadgerAppDelegate.self) private var appDelegate
    @State private var environment = AppEnvironment()

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(environment)
                .task {
                    await environment.bootstrap()
                }
        }
    }
}
