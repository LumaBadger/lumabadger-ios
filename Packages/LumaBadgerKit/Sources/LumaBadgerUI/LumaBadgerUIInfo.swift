import Foundation

public enum LumaBadgerUIInfo {
    /// Settings shows the full product name. The Home Screen uses CFBundleDisplayName.
    public static let appName = "LumaBadger Player"

    public static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    public static var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
    }

    /// Marketing version with build number, e.g. "0.1.0 (1)".
    public static var versionDisplay: String {
        switch (appVersion.isEmpty, buildNumber.isEmpty) {
        case (false, false): return "\(appVersion) (\(buildNumber))"
        case (false, true): return appVersion
        case (true, false): return buildNumber
        case (true, true): return "—"
        }
    }
}
