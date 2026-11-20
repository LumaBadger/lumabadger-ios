#if canImport(UIKit)
import SwiftUI
import OpenVideoCore

public struct BrowseTabView: View {
    @Environment(AppEnvironment.self) private var app

    public init() {}

    public var body: some View {
        NavigationStack {
            Group {
                if app.activeServer != nil, app.client != nil {
                    FileBrowserView(path: "/")
                } else {
                    ServerDiscoveryView()
                }
            }
        }
    }
}

public struct FileBrowserView: View {
    @Environment(AppEnvironment.self) private var app
    private let path: String

    public init(path: String) {
        self.path = path
    }

    public var body: some View {
        List {
            Section {
                LabeledContent("Server", value: app.activeServer?.name ?? "None")
                LabeledContent("Path", value: path)
            }
            Section {
                ContentUnavailableView(
                    "File Browsing",
                    systemImage: "folder",
                    description: Text("Folder browsing is coming up in the next milestone.")
                )
            }
        }
        .navigationTitle(app.activeServer?.name ?? "Browse")
    }
}
#endif
