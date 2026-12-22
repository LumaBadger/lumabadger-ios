#if canImport(UIKit)
import SwiftUI
import LumaBadgerCore
import LumaBadgerNetwork

public struct MediaThumbnailView: View {
    public let item: MediaItem
    public let client: LumaBadgerAPIClient

    @State private var image: UIImage?

    public init(item: MediaItem, client: LumaBadgerAPIClient) {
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
        .task(id: "\(item.id)-\(cacheVersion)") {
            await load()
        }
    }

    private var cacheVersion: String {
        item.modifiedAt.map { String($0.timeIntervalSince1970) } ?? ""
    }

    private var iconName: String {
        switch item.kind {
        case .audio: return "waveform"
        case .folder: return "folder"
        case .video: return "film"
        case .image: return "photo"
        case .other: return "doc"
        }
    }

    private func load() async {
        guard item.kind == .video || item.kind == .audio || item.isImage else { return }

        if item.kind == .video || item.kind == .audio,
           let request = try? client.thumbnailRequest(mediaID: item.id),
           let data = await ThumbnailCache.shared.imageData(for: request, version: cacheVersion) {
            image = await ImageDecoder.image(from: data, maxPixelSize: 480)
            return
        }

        guard item.isImage,
              let request = try? client.downloadRequest(mediaID: item.id),
              let data = await ThumbnailCache.shared.imageData(
                  for: request,
                  maxDimension: 480,
                  version: cacheVersion
              ) else {
            return
        }
        image = await ImageDecoder.image(from: data, maxPixelSize: 480)
    }
}
#endif
