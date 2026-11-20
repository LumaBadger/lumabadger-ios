#if canImport(UIKit)
import SwiftUI
import OpenVideoCore
import OpenVideoNetwork

public struct MediaThumbnailView: View {
    public let item: MediaItem
    public let client: OpenVideoAPIClient

    @State private var image: UIImage?

    public init(item: MediaItem, client: OpenVideoAPIClient) {
        self.item = item
        self.client = client
    }

    public var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.secondary.opacity(0.12))

            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: iconName)
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 96, height: 56)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityHidden(true)
        .task(id: item.id) {
            await load()
        }
    }

    private var iconName: String {
        switch item.kind {
        case .audio: return "waveform"
        case .folder: return "folder"
        case .video: return "film"
        case .other: return "doc"
        }
    }

    private func load() async {
        guard item.kind == .video || item.kind == .audio else { return }
        guard let request = try? client.thumbnailRequest(mediaID: item.id) else { return }
        guard let data = await ThumbnailCache.shared.imageData(for: request) else { return }
        image = UIImage(data: data)
    }
}
#endif
