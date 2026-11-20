import SwiftUI
import OpenVideoUI

@main
struct OpenVideoApp: App {
    @UIApplicationDelegateAdaptor(OpenVideoAppDelegate.self) private var appDelegate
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
