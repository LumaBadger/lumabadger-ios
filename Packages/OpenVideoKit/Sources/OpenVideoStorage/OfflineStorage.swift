import Foundation
import CryptoKit

/// Locations for finished downloads. Files live in Application Support so iOS
/// does not purge them, and are excluded from iCloud backups.
public enum OfflineStorage {
    public static func downloadsDirectory() throws -> URL {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let folder = support
            .appendingPathComponent("OpenVideo", isDirectory: true)
            .appendingPathComponent("Downloads", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    public static func destination(for mediaID: String, name: String) throws -> URL {
        let digest = SHA256.hash(data: Data(mediaID.utf8))
        let hashed = digest.map { String(format: "%02x", $0) }.joined()
        let ext = (name as NSString).pathExtension
        let filename = ext.isEmpty ? hashed : "\(hashed).\(ext)"
        return try downloadsDirectory().appendingPathComponent(filename)
    }

    public static func excludeFromBackup(_ url: URL) {
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var mutable = url
        try? mutable.setResourceValues(values)
    }
}
