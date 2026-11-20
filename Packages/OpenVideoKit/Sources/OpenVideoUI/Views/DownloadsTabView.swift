#if canImport(UIKit)
import SwiftUI

public struct DownloadsTabView: View {
    public init() {}

    public var body: some View {
        NavigationStack {
            EmptyStateView(
                title: "No Downloads",
                message: "Media saved for offline playback will live here.",
                systemImage: "arrow.down.circle"
            )
            .navigationTitle("Downloads")
        }
    }
}
#endif
