#if canImport(UIKit)
import SwiftUI
import OpenVideoCore
import OpenVideoNetwork

public struct ImageViewerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var isLoading = true
    @State private var errorMessage: String?

    private let item: MediaItem
    private let client: OpenVideoAPIClient

    public init(item: MediaItem, client: OpenVideoAPIClient) {
        self.item = item
        self.client = client
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if isLoading {
                    ProgressView("Loading image…")
                        .tint(.white)
                        .foregroundStyle(.white)
                } else if let errorMessage {
                    ContentUnavailableView(
                        "Could Not Load Image",
                        systemImage: "photo.badge.exclamationmark",
                        description: Text(errorMessage)
                    )
                    .foregroundStyle(.white)
                }
            }
            .navigationTitle(item.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                await load()
            }
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let data = try await client.imageData(mediaID: item.id)
            guard let decoded = UIImage(data: data) else {
                errorMessage = "The server returned a file that is not a supported image."
                return
            }
            image = decoded
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
#endif
