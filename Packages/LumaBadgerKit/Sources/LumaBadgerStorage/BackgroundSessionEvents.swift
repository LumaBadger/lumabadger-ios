import Foundation

/// Bridges UIKit's background URLSession relaunch callback to the download
/// manager, which calls `complete()` once it has processed pending events.
public final class BackgroundSessionEvents: @unchecked Sendable {
    public static let shared = BackgroundSessionEvents()

    private let lock = NSLock()
    private var handler: (() -> Void)?

    private init() {}

    public func store(_ handler: @escaping () -> Void) {
        lock.lock()
        self.handler = handler
        lock.unlock()
    }

    public func complete() {
        lock.lock()
        let handler = self.handler
        self.handler = nil
        lock.unlock()
        handler?()
    }
}
