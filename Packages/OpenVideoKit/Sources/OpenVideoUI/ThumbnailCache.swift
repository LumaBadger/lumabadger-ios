#if canImport(UIKit)
import CryptoKit
import Foundation

/// Two-level (memory + disk) cache for authenticated thumbnail requests.
public actor ThumbnailCache {
    public static let shared = ThumbnailCache()

    private var memory: [String: Data] = [:]
    private var inFlight: [String: Task<Data?, Never>] = [:]
    private var generation = 0
    private let session: URLSession
    private let folder: URL?

    public init(session: URLSession = .shared) {
        self.session = session
        let caches = try? FileManager.default.url(
            for: .cachesDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        folder = caches?.appendingPathComponent("OpenVideo/Thumbnails", isDirectory: true)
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

        if let cached = memory[key] { return cached }
        if let disk = readFromDisk(key: key) {
            memory[key] = disk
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
            memory[key] = data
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
        memory.removeAll()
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
    }
}
#endif
