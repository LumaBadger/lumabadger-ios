#if canImport(UIKit)
import SwiftUI

public struct HistoryTabView: View {
    public init() {}

    public var body: some View {
        NavigationStack {
            EmptyStateView(
                title: "No History Yet",
                message: "Videos you watch will appear here with resume progress.",
                systemImage: "clock.arrow.circlepath"
            )
            .navigationTitle("History")
        }
    }
}
#endif
