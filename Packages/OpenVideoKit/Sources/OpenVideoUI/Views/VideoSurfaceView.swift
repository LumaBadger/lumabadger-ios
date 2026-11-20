#if canImport(UIKit)
import SwiftUI
import AVFoundation

/// A UIView-backed AVPlayerLayer so video gravity and aspect fitting stay
/// under our control (no app-wide orientation lock).
public struct VideoSurfaceView: UIViewRepresentable {
    public let player: AVPlayer
    public let gravity: AVLayerVideoGravity

    public init(player: AVPlayer, gravity: AVLayerVideoGravity) {
        self.player = player
        self.gravity = gravity
    }

    public func makeUIView(context: Context) -> PlayerLayerContainerView {
        let view = PlayerLayerContainerView()
        view.playerLayer.videoGravity = gravity
        view.playerLayer.player = player
        return view
    }

    public func updateUIView(_ view: PlayerLayerContainerView, context: Context) {
        view.playerLayer.videoGravity = gravity
        view.playerLayer.player = player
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
