#if canImport(UIKit)
import Foundation
import ImageIO
import UIKit

/// Decodes and downsamples image data away from the main thread.
enum ImageDecoder {
    private struct DecodedImage: @unchecked Sendable {
        let image: UIImage
    }

    nonisolated static func image(from data: Data, maxPixelSize: Int) async -> UIImage? {
        let decoded: DecodedImage? = await Task.detached(priority: .userInitiated) { () -> DecodedImage? in
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
                return nil
            }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
            ]
            guard let cgImage = CGImageSourceCreateThumbnailAtIndex(
                source,
                0,
                options as CFDictionary
            ) else {
                return nil
            }
            return DecodedImage(image: UIImage(cgImage: cgImage))
        }.value
        return decoded?.image
    }
}
#endif
