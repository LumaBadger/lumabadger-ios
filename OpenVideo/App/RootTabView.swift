import SwiftUI
import OpenVideoUI

struct RootTabView: View {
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
    }
}

#Preview {
    RootTabView()
        .environment(AppEnvironment())
}
