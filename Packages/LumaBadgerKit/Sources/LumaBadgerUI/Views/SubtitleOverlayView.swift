#if canImport(UIKit)
import SwiftUI
import LumaBadgerCore

/// Pins subtitle text to the letterboxed video rect rather than the screen,
/// so captions stay inside portrait and ultra-wide frames alike.
public struct SubtitleOverlayView: View {
    public let text: String?
    public let videoAspectRatio: Double?

    public init(text: String?, videoAspectRatio: Double?) {
        self.text = text
        self.videoAspectRatio = videoAspectRatio
    }

    public var body: some View {
        GeometryReader { proxy in
            if let text, !text.isEmpty {
                let rect = videoRect(in: proxy.size)
                Text(text)
                    .font(.system(size: 19, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.9), radius: 2, y: 1)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
                    .frame(width: max(rect.width * 0.94, 120))
                    .position(x: rect.midX, y: max(rect.maxY - 56, 24))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func videoRect(in size: CGSize) -> CGRect {
        guard let videoAspectRatio else {
            return CGRect(origin: .zero, size: size)
        }
        return AspectRatioLayout.videoRect(aspectRatio: videoAspectRatio, in: size)
    }
}
#endif
