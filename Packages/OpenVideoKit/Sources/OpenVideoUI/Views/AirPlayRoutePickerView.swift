#if canImport(UIKit) && canImport(AVKit)
import AVKit
import SwiftUI

/// The system AirPlay route picker, embedded directly in our controls so users
/// can choose an audio or video route without leaving the player.
public struct AirPlayRoutePickerView: UIViewRepresentable {
    public init() {}

    public func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.activeTintColor = .white
        view.prioritizesVideoDevices = true
        view.backgroundColor = .clear
        return view
    }

    public func updateUIView(_ view: AVRoutePickerView, context: Context) {
        view.tintColor = .white
        view.activeTintColor = .white
        view.prioritizesVideoDevices = true
    }
}
#endif
