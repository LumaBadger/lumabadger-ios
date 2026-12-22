#if canImport(UIKit)
import UIKit
import LumaBadgerStorage

/// Minimal app delegate so background URLSession events can be acknowledged
/// when iOS relaunches the app to finish downloads.
@MainActor
public final class LumaBadgerAppDelegate: NSObject, UIApplicationDelegate {
    public override init() {
        super.init()
    }

    public func application(
        _ application: UIApplication,
        handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        BackgroundSessionEvents.shared.store(completionHandler)
    }
}
#endif
