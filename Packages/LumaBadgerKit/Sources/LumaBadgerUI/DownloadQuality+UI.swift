import Foundation
import LumaBadgerCore

extension DownloadQuality: Identifiable {
    public static let conversionQualityDefaultsKey = "conversionQuality"

    private static let legacyDefaultsValues: [String: DownloadQuality] = [
        "high": .p1080,
        "medium": .p720,
        "low": .p480
    ]

    /// Rewrites stored `high`/`medium`/`low` conversion qualities to the
    /// explicit rendition values used by the version-6 server contract.
    public static func migrateLegacyDefaults(_ defaults: UserDefaults = .standard) {
        guard let stored = defaults.string(forKey: conversionQualityDefaultsKey),
              let migrated = legacyDefaultsValues[stored] else { return }
        defaults.set(migrated.rawValue, forKey: conversionQualityDefaultsKey)
    }

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .original: "Original"
        case .p1080: "1080p"
        case .p720: "720p"
        case .p480: "480p"
        }
    }
}
