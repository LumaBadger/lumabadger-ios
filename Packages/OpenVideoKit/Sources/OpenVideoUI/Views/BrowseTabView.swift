#if canImport(UIKit)
import SwiftUI
import OpenVideoCore

public struct BrowseTabView: View {
    @Environment(AppEnvironment.self) private var app

    public init() {}

    public var body: some View {
        NavigationStack {
            Group {
                if let client = app.client, let server = app.activeServer {
                    FileBrowserView(client: client, path: "/")
                        .id(server.id)
                } else {
                    ServerDiscoveryView()
                }
            }
            .toolbar {
                ToolbarItem(placement: .principal) {
                    if app.isConnected {
                        ConnectionStatusHeader()
                    }
                }
            }
        }
    }
}
#endif
