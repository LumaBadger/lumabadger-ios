#if canImport(UIKit)
import SwiftUI
import AVFoundation

/// A UIView-backed AVPlayerLayer so video gravity and aspect fitting stay
/// under our control (no app-wide orientation lock).
public struct VideoSurfaceView: UIViewRepresentable {
    public let player: AVPlayer
    public let gravity: AVLayerVideoGravity
    public let pictureInPicture: PictureInPictureController?

    public init(
        player: AVPlayer,
        gravity: AVLayerVideoGravity,
        pictureInPicture: PictureInPictureController? = nil
    ) {
        self.player = player
        self.gravity = gravity
        self.pictureInPicture = pictureInPicture
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(pictureInPicture: pictureInPicture)
    }

    public func makeUIView(context: Context) -> PlayerLayerContainerView {
        let view = PlayerLayerContainerView()
        view.playerLayer.videoGravity = gravity
        view.playerLayer.player = player
        context.coordinator.attach(to: view.playerLayer)
        return view
    }

    public func updateUIView(_ view: PlayerLayerContainerView, context: Context) {
        view.playerLayer.videoGravity = gravity
        view.playerLayer.player = player
        context.coordinator.attach(to: view.playerLayer)
    }

    public static func dismantleUIView(_ view: PlayerLayerContainerView, coordinator: Coordinator) {
        coordinator.detach()
        view.playerLayer.player = nil
    }

    public final class Coordinator {
        private let pictureInPicture: PictureInPictureController?

        init(pictureInPicture: PictureInPictureController?) {
            self.pictureInPicture = pictureInPicture
        }

        @MainActor
        func attach(to playerLayer: AVPlayerLayer) {
            pictureInPicture?.attach(playerLayer)
        }

        @MainActor
        func detach() {
            pictureInPicture?.detach()
        }
    }
}

public final class PlayerLayerContainerView: UIView {
    public override class var layerClass: AnyClass { AVPlayerLayer.self }

    public var playerLayer: AVPlayerLayer {
        layer as! AVPlayerLayer
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) is unavailable")
    }
}
#endif
