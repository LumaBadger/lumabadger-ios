#if canImport(UIKit)
import SwiftUI
import Photos
import OpenVideoCore
import OpenVideoNetwork

public struct ImageViewerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selection: MediaItem.ID
    @State private var loadedImages: [MediaItem.ID: UIImage] = [:]
    @State private var isSaving = false
    @State private var toast: String?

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

    private var currentImage: UIImage? {
        loadedImages[selection]
    }

    public var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()

                TabView(selection: $selection) {
                    ForEach(items) { item in
                        ImagePageView(item: item, client: client) { image in
                            loadedImages[item.id] = image
                        }
                        .tag(item.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: items.count > 1 ? .always : .never))
                .indexViewStyle(.page(backgroundDisplayMode: .interactive))
            }
            .navigationTitle(currentItem.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        saveCurrentImage()
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Image(systemName: "square.and.arrow.down")
                        }
                    }
                    .disabled(currentImage == nil || isSaving)
                    .accessibilityLabel("Save to Photos")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .overlay(alignment: .bottom) {
                if let toast {
                    Label(toast, systemImage: "checkmark.circle.fill")
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.bottom, 24)
                        .transition(.opacity)
                }
            }
        }
    }

    private func saveCurrentImage() {
        guard let image = currentImage, !isSaving else { return }
        isSaving = true
        Task {
            defer { isSaving = false }
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                showToast("Allow Photos access in Settings to save images.")
                return
            }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.creationRequestForAsset(from: image)
                }
                showToast("Saved to Photos")
            } catch {
                showToast("Could not save image: \(error.localizedDescription)")
            }
        }
    }

    private func showToast(_ message: String) {
        withAnimation { toast = message }
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            if toast == message {
                withAnimation { toast = nil }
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
    let onImageLoaded: (UIImage) -> Void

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
            onImageLoaded(decoded)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
#endif
