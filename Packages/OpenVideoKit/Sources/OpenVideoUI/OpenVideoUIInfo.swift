import Foundation

public enum OpenVideoUIInfo {
    /// User-visible app name from the running bundle, so branding changes in
    /// the app shell are reflected without editing shared UI code.
    public static var appName: String {
        if let displayName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String,
           !displayName.isEmpty {
            return displayName
        }
        if let bundleName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String,
           !bundleName.isEmpty {
            return bundleName
        }
        return "OpenVideo"
    }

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
