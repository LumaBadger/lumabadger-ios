#if canImport(UIKit)
import SwiftUI

/// Shown when the server reports a capability version the client cannot use.
///
/// The client stops talking to the server at this point; the user has to
/// update the server before the app can browse or play anything.
public struct ServerUpdateRequiredView: View {
    private let message: String
    private let onRetry: (() -> Void)?

    public init(message: String, onRetry: (() -> Void)? = nil) {
        self.message = message
        self.onRetry = onRetry
    }

    public var body: some View {
        ContentUnavailableView {
            Label("Server Update Required", systemImage: "exclamationmark.arrow.triangle.2.circlepath")
        } description: {
            Text(message)
        } actions: {
            if let onRetry {
                Button("Try Again", action: onRetry)
                    .buttonStyle(.borderedProminent)
            }
        }
    }
}
#endif
