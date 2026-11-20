#if canImport(UIKit) && canImport(AVKit)
import AVFoundation
import AVKit
import Foundation
import Observation

/// Bridges an `AVPlayerLayer` to `AVPictureInPictureController` and exposes its
/// state to SwiftUI.
@MainActor
@Observable
public final class PictureInPictureController {
    public private(set) var isActive = false
    public let isSupported = AVPictureInPictureController.isPictureInPictureSupported()
    public var onRestore: (@MainActor () -> Void)?

    private var controller: AVPictureInPictureController?
    private weak var attachedLayer: AVPlayerLayer?
    private let delegate = PictureInPictureDelegate()

    public init() {
        delegate.owner = self
    }

    public var isAvailable: Bool {
        isSupported && attachedLayer != nil
    }

    public func toggle() {
        isActive ? stop() : start()
    }

    public func start() {
        guard let controller, controller.isPictureInPicturePossible else { return }
        controller.startPictureInPicture()
    }

    public func stop() {
        controller?.stopPictureInPicture()
    }

    func attach(_ playerLayer: AVPlayerLayer) {
        guard attachedLayer !== playerLayer else { return }
        detach()
        attachedLayer = playerLayer
        guard isSupported else { return }

        guard let controller = AVPictureInPictureController(playerLayer: playerLayer) else { return }
        controller.delegate = delegate
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        self.controller = controller
    }

    func detach() {
        controller?.delegate = nil
        controller = nil
        attachedLayer = nil
        isActive = false
    }

    fileprivate func handleDidStart() {
        isActive = true
    }

    fileprivate func handleDidStop() {
        isActive = false
    }

    fileprivate func handleRestore() {
        onRestore?()
    }
}

@MainActor
private final class PictureInPictureDelegate: NSObject, @preconcurrency AVPictureInPictureControllerDelegate {
    weak var owner: PictureInPictureController?

    func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
        owner?.handleDidStart()
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
        owner?.handleDidStop()
    }

    func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: any Error
    ) {
        owner?.handleDidStop()
    }

    func pictureInPictureController(
        _ controller: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        owner?.handleRestore()
        completionHandler(true)
    }
}
#endif
