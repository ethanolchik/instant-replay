import Foundation

/// Best-effort removal of credentials from text before it is stored.
public enum Redactor {
    private static let rules: [(NSRegularExpression, String)] = [
        (#"-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?(-----END [A-Z ]*PRIVATE KEY-----|$)"#, "[redacted private key]"),
        (#"\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]*"#, "[redacted]"),
        (#"\b(sk|pk|rk)[-_][A-Za-z0-9_-]{16,}"#, "[redacted]"),
        (#"\b(gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|xox[abprs]-[A-Za-z0-9-]{10,}|AKIA[0-9A-Z]{16}|AIza[A-Za-z0-9_-]{30,})"#, "[redacted]"),
        (#"(?i)\b(bearer|basic)\s+[A-Za-z0-9._~+/=-]{8,}"#, "$1 [redacted]"),
        (#"([a-zA-Z][a-zA-Z0-9+.-]*://[^\s:/@]*):[^\s/@]+@"#, "$1:[redacted]@"),
        (#"(?i)([A-Za-z0-9_-]*(?:password|passwd|secret|api[_-]?key|access[_-]?token|auth[_-]?token|refresh[_-]?token|private[_-]?key)["']?\s*[:=]\s*["']?)(?!\[redacted)[^\s"'&,;]{4,}"#, "$1[redacted]"),
        (#"(?i)([?&](?:token|key|code|signature|sig)=)[^&\s"']+"#, "$1[redacted]"),
    ].map { (try! NSRegularExpression(pattern: $0.0), $0.1) }

    public static func redact(_ text: String) -> String {
        var result = text
        for (regex, template) in rules {
            result = regex.stringByReplacingMatches(
                in: result, range: NSRange(result.startIndex..., in: result), withTemplate: template)
        }
        return result
    }
}

/// Turns raw terminal bytes into clean lines.
public struct LineAssembler {
    private var buffer = Data()
    private static let ansi = try! NSRegularExpression(
        pattern: "\u{1B}(?:\\[[0-?]*[ -/]*[@-~]|\\][^\u{07}\u{1B}]*(?:\u{07}|\u{1B}\\\\)|[@-Z\\\\-_=>])")

    public init() {}

    public mutating func append(_ data: Data) -> [String] {
        buffer.append(data)
        var lines: [String] = []
        while let newline = buffer.firstIndex(of: 0x0A) {
            lines.append(Self.clean(buffer[buffer.startIndex..<newline]))
            buffer = Data(buffer[(newline + 1)...])
        }
        if buffer.count > 16_384 {
            lines.append(Self.clean(buffer))
            buffer.removeAll()
        }
        return lines.filter { !$0.isEmpty }
    }

    public mutating func flush() -> String? {
        defer { buffer.removeAll() }
        let line = Self.clean(buffer)
        return line.isEmpty ? nil : line
    }

    static func clean(_ data: Data) -> String {
        let raw = String(decoding: data, as: UTF8.self)
        let stripped = ansi.stringByReplacingMatches(
            in: raw, range: NSRange(raw.startIndex..., in: raw), withTemplate: "")
        // A carriage return redraws the line, so only the last version was visible.
        let visible = stripped.unicodeScalars.split(separator: "\r").last.map { String($0) } ?? ""
        let printable = visible.unicodeScalars.filter { $0.value >= 32 || $0 == "\t" }
        var end = String(String.UnicodeScalarView(printable))
        while end.last?.isWhitespace == true { end.removeLast() }
        return end
    }
}

public enum LogReader {
    private static let url = try! NSRegularExpression(
        pattern: #"https?://(?:localhost|127\.0\.0\.1|0\.0\.0\.0|\[::1?\]|[a-z0-9-]+\.localhost)(?::\d+)?(?:/[^\s"'<>)\]]*)?"#,
        options: .caseInsensitive)
    private static let error = try! NSRegularExpression(
        pattern: #"\b(?:[A-Za-z]*Error|[A-Za-z]*Exception|ERR!|FATAL|panic|Traceback|Unhandled|ECONNREFUSED|EADDRINUSE)\b|^\s*(?:error|fatal)\b|\b(?:ERROR)\b|" 5\d\d |\s5\d\d in \d"#)
    private static let warning = try! NSRegularExpression(pattern: #"(?i)\b(?:warn|warning|deprecated)\b"#)

    public static func localURL(in line: String) -> URL? {
        guard let match = url.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let range = Range(match.range, in: line) else { return nil }
        let text = line[range]
            .replacingOccurrences(of: "0.0.0.0", with: "localhost")
            .replacingOccurrences(of: "[::]", with: "localhost")
        return URL(string: text.trimmingCharacters(in: CharacterSet(charactersIn: ".,;")))
    }

    public static func level(of line: String) -> EventLevel {
        let range = NSRange(line.startIndex..., in: line)
        if error.firstMatch(in: line, range: range) != nil { return .error }
        if warning.firstMatch(in: line, range: range) != nil { return .warning }
        return .info
    }
}
