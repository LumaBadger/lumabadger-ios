import SwiftUI
import OpenVideoUI

struct RootTabView: View {
    var body: some View {
        TabView {
            BrowseTabView()
                .tabItem {
                    Label("Browse", systemImage: "folder")
                }

            HistoryTabView()
                .tabItem {
                    Label("History", systemImage: "clock.arrow.circlepath")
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
    }
}

#Preview {
    RootTabView()
        .environment(AppEnvironment())
}
