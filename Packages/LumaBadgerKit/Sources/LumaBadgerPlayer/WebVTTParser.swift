import Foundation

public struct SubtitleCue: Identifiable, Equatable, Sendable {
    public let id: Int
    public let start: Double
    public let end: Double
    public let text: String

    public init(id: Int, start: Double, end: Double, text: String) {
        self.id = id
        self.start = start
        self.end = end
        self.text = text
    }

    public func contains(_ time: Double) -> Bool {
        time >= start && time < end
    }
}

public enum WebVTTError: LocalizedError, Sendable {
    case emptyDocument

    public var errorDescription: String? {
        switch self {
        case .emptyDocument:
            return "The subtitle file did not contain any cues."
        }
    }
}

/// Minimal WebVTT parser covering the cue timing and payload that LumaBadger's
/// server emits. Styling and region directives are ignored because subtitles
/// are rendered by our own overlay.
public enum WebVTTParser {
    public static func parse(_ source: String) throws -> [SubtitleCue] {
        let normalized = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{FEFF}", with: "")
        var lines = normalized.components(separatedBy: "\n")

        if let headerIndex = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
            let header = lines[headerIndex].trimmingCharacters(in: .whitespaces)
            if header.hasPrefix("WEBVTT") {
                lines.removeFirst(headerIndex + 1)
            }
        }

        var cues: [SubtitleCue] = []
        var index = 0
        var nextID = 0

        while index < lines.count {
            let line = lines[index].trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                index += 1
                continue
            }

            if line.hasPrefix("NOTE") || line.hasPrefix("STYLE") || line.hasPrefix("REGION") {
                index = skipBlock(lines, from: index)
                continue
            }

            var timingLine = line
            if !line.contains("-->") {
                index += 1
                guard index < lines.count else { break }
                timingLine = lines[index].trimmingCharacters(in: .whitespaces)
            }

            guard let timing = parseTiming(timingLine) else {
                index += 1
                continue
            }

            index += 1
            var payload: [String] = []
            while index < lines.count {
                let textLine = lines[index]
                if textLine.trimmingCharacters(in: .whitespaces).isEmpty { break }
                payload.append(textLine)
                index += 1
            }

            let text = clean(payload.joined(separator: "\n"))
            if !text.isEmpty {
                cues.append(SubtitleCue(id: nextID, start: timing.start, end: timing.end, text: text))
                nextID += 1
            }
        }

        guard !cues.isEmpty else { throw WebVTTError.emptyDocument }
        return cues
    }

    private static func skipBlock(_ lines: [String], from start: Int) -> Int {
        var index = start
        while index < lines.count, !lines[index].trimmingCharacters(in: .whitespaces).isEmpty {
            index += 1
        }
        return index
    }

    private static func parseTiming(_ line: String) -> (start: Double, end: Double)? {
        let parts = line.components(separatedBy: "-->")
        guard parts.count == 2 else { return nil }
        guard let start = parseTimestamp(parts[0]), let end = parseTimestamp(parts[1]) else { return nil }
        guard end > start else { return nil }
        return (start, end)
    }

    private static func parseTimestamp(_ raw: String) -> Double? {
        let token = raw.trimmingCharacters(in: .whitespaces)
            .components(separatedBy: .whitespaces)
            .first ?? ""
        let normalized = token.replacingOccurrences(of: ",", with: ".")
        let components = normalized.components(separatedBy: ":")
        guard components.count == 2 || components.count == 3 else { return nil }

        var hours = 0.0
        var minutesIndex = 0
        if components.count == 3 {
            guard let value = Double(components[0]) else { return nil }
            hours = value
            minutesIndex = 1
        }
        guard let minutes = Double(components[minutesIndex]),
              let seconds = Double(components[minutesIndex + 1]),
              minutes >= 0, seconds >= 0, seconds < 60 else {
            return nil
        }
        return hours * 3600 + minutes * 60 + seconds
    }

    private static func clean(_ raw: String) -> String {
        var text = raw.replacingOccurrences(
            of: "<[^>]+>",
            with: "",
            options: .regularExpression
        )
        let entities = [
            ("&amp;", "&"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&quot;", "\""),
            ("&#39;", "'")
        ]
        for (entity, replacement) in entities {
            text = text.replacingOccurrences(of: entity, with: replacement)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public actor SubtitleLoader {
    private var cache: [URL: [SubtitleCue]] = [:]

    public init() {}

    public func cues(for url: URL, token: String?) async throws -> [SubtitleCue] {
        if let cached = cache[url] {
            return cached
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        if let token, !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        let cues = try WebVTTParser.parse(String(decoding: data, as: UTF8.self))
        cache[url] = cues
        return cues
    }
}
