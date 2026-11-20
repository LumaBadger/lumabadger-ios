import SwiftUI
import OpenVideoUI

@main
struct OpenVideoApp: App {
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
