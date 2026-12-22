#if canImport(UIKit)
import CryptoKit
import Foundation

/// Two-level (memory + disk) cache for authenticated thumbnail requests.
public actor ThumbnailCache {
    public static let shared = ThumbnailCache()

    private let memory = NSCache<NSString, NSData>()
    private var inFlight: [String: Task<Data?, Never>] = [:]
    private var generation = 0
    private var writesSincePrune = 0
    private let session: URLSession
    private let folder: URL?

    private static let memoryLimit = 32 * 1024 * 1024
    private static let diskLimit: Int64 = 256 * 1024 * 1024

    public init(session: URLSession = .shared) {
        self.session = session
        memory.totalCostLimit = Self.memoryLimit
        memory.countLimit = 400
        let caches = try? FileManager.default.url(
            for: .cachesDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        folder = caches?.appendingPathComponent("LumaBadger/Thumbnails", isDirectory: true)
        if let folder {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    public func imageData(
        for request: URLRequest,
        maxDimension: Int = 480,
        version: String? = nil
    ) async -> Data? {
        guard let url = request.url else { return nil }
        let key = Self.key(for: url, maxDimension: maxDimension, version: version)

        if let cached = memory.object(forKey: key as NSString) {
            return cached as Data
        }
        if let disk = readFromDisk(key: key) {
            memory.setObject(disk as NSData, forKey: key as NSString, cost: disk.count)
            return disk
        }
        if let task = inFlight[key] {
            return await task.value
        }

        let session = self.session
        let generation = self.generation
        let task = Task<Data?, Never> {
            guard let (data, response) = try? await session.data(for: request),
                  let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  !data.isEmpty else {
                return nil
            }
            return data
        }
        inFlight[key] = task
        let data = await task.value
        inFlight[key] = nil

        if let data, generation == self.generation {
            memory.setObject(data as NSData, forKey: key as NSString, cost: data.count)
            writeToDisk(data, key: key)
        }
        return data
    }

    public func totalBytes() -> Int64 {
        guard let folder else { return 0 }
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        return files.reduce(into: Int64(0)) { total, file in
            guard let values = try? file.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true else {
                return
            }
            total += Int64(values.totalFileAllocatedSize ?? 0)
        }
    }

    public func removeAll() {
        generation += 1
        for task in inFlight.values {
            task.cancel()
        }
        inFlight.removeAll()
        memory.removeAllObjects()
        if let folder {
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    private static func key(for url: URL, maxDimension: Int, version: String?) -> String {
        let value = "\(url.absoluteString)#\(maxDimension)#\(version ?? "")"
        let digest = SHA256.hash(data: Data(value.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func readFromDisk(key: String) -> Data? {
        guard let folder else { return nil }
        return try? Data(contentsOf: folder.appendingPathComponent(key))
    }

    private func writeToDisk(_ data: Data, key: String) {
        guard let folder else { return }
        try? data.write(to: folder.appendingPathComponent(key), options: .atomic)

        writesSincePrune += 1
        guard writesSincePrune >= 32 else { return }
        writesSincePrune = 0
        pruneDiskIfNeeded()
    }

    /// Drops the oldest thumbnail files when the disk cache exceeds its limit.
    private func pruneDiskIfNeeded() {
        guard let folder else { return }
        let keys: Set<URLResourceKey> = [
            .isRegularFileKey,
            .totalFileAllocatedSizeKey,
            .contentModificationDateKey
        ]
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        var entries: [(url: URL, bytes: Int64, modified: Date)] = []
        var total: Int64 = 0
        for file in files {
            guard let values = try? file.resourceValues(forKeys: keys),
                  values.isRegularFile == true else {
                continue
            }
            let bytes = Int64(values.totalFileAllocatedSize ?? 0)
            total += bytes
            entries.append((
                url: file,
                bytes: bytes,
                modified: values.contentModificationDate ?? .distantPast
            ))
        }

        guard total > Self.diskLimit else { return }
        for entry in entries.sorted(by: { $0.modified < $1.modified }) {
            guard total > Self.diskLimit else { break }
            try? FileManager.default.removeItem(at: entry.url)
            total -= entry.bytes
        }
    }
}
#endif
