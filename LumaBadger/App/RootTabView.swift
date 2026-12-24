import SwiftUI
import LumaBadgerUI

struct RootTabView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            BrowseTabView()
                .tabItem {
                    Label("Browse", systemImage: "folder")
                }

            DownloadsTabView()
                .tabItem {
                    Label("Downloads", systemImage: "arrow.down.circle")
                }

            SettingsTabView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape")
                }
        }
        .task(id: app.connectedGeneration) {
            await app.refreshAdvertisedEndpoints()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task {
                await app.refreshConnection()
                await app.downloads?.reconcileOrphanedDownloads()
                await app.downloads?.resumePendingJobs()
            }
        }
    }
}

#Preview {
    RootTabView()
        .environment(AppEnvironment())
}
