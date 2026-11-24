#if canImport(UIKit)
import SwiftUI
import OpenVideoCore
import OpenVideoNetwork

public struct ImageViewerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selection: MediaItem.ID

    private let items: [MediaItem]
    private let client: OpenVideoAPIClient

    public init(items: [MediaItem], startItem: MediaItem, client: OpenVideoAPIClient) {
        let resolved = items.isEmpty ? [startItem] : items
        self.items = resolved
        self.client = client
        _selection = State(initialValue: startItem.id)
    }

    private var currentItem: MediaItem {
        items.first { $0.id == selection } ?? items[0]
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                TabView(selection: $selection) {
                    ForEach(items) { item in
                        ImagePageView(item: item, client: client)
                            .tag(item.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: items.count > 1 ? .always : .never))
                .indexViewStyle(.page(backgroundDisplayMode: .interactive))
            }
            .navigationTitle(currentItem.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct ImagePageView: View {
    @State private var image: UIImage?
    @State private var isLoading = true
    @State private var errorMessage: String?

    let item: MediaItem
    let client: OpenVideoAPIClient

    var body: some View {
        ZStack {
            Color.black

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
        .task {
            await load()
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
