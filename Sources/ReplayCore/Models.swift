import Foundation

public enum EventKind: String, Codable, CaseIterable, Sendable {
    case action, navigation, request, console, server
}

public enum EventLevel: String, Codable, Sendable { case info, warning, error }

public struct ReplayEvent: Codable, Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var time: Date
    public var kind: EventKind
    public var level: EventLevel
    public var title: String
    public var detail: String?
    public var status: Int?
    public var duration: Double?

    public init(time: Date = .now, kind: EventKind, level: EventLevel = .info, title: String,
                detail: String? = nil, status: Int? = nil, duration: Double? = nil) {
        self.time = time
        self.kind = kind
        self.level = level
        self.title = Redactor.redact(title)
        self.detail = detail.map(Redactor.redact)
        self.status = status
        self.duration = duration
    }
}

public struct Frame: Sendable {
    public var time: Date
    public var data: Data
    public init(time: Date, data: Data) { self.time = time; self.data = data }
}

public struct FrameRef: Codable, Hashable, Sendable {
    /// Seconds from the start of the replay.
    public var offset: Double
    public var file: String
}

public struct GitState: Codable, Hashable, Sendable {
    public var branch: String
    public var commit: String
    public var diff: String
    public var untracked: [String]
}

public struct Replay: Codable, Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var title: String
    public var start: Date
    public var end: Date
    public var command: String?
    public var projectPath: String?
    public var pageURL: String?
    public var events: [ReplayEvent]
    public var frames: [FrameRef] = []
    public var git: GitState?
    public var trimStart: Double
    public var trimEnd: Double
    public var hidden: Set<UUID> = []
    /// What went wrong, in the person's own words.
    public var note: String?

    public init(title: String, start: Date, end: Date, command: String?, projectPath: String?,
                pageURL: String?, events: [ReplayEvent]) {
        self.title = title
        self.start = start
        self.end = end
        self.command = command
        self.projectPath = projectPath
        self.pageURL = pageURL
        self.events = events
        trimStart = 0
        trimEnd = end.timeIntervalSince(start)
    }

    public var duration: Double { end.timeIntervalSince(start) }
    public func offset(of event: ReplayEvent) -> Double { event.time.timeIntervalSince(start) }
    public var errorCount: Int { events.count { $0.level == .error } }

    /// Events that survive the trim and have not been hidden by the user.
    public var exportedEvents: [ReplayEvent] {
        events.filter {
            let t = offset(of: $0)
            return t >= trimStart - 0.001 && t <= trimEnd + 0.001 && !hidden.contains($0.id)
        }
    }

    /// The frame showing at `offset`: the latest one at or before it.
    public func frame(at offset: Double) -> FrameRef? {
        var lo = 0, hi = frames.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if frames[mid].offset <= offset { lo = mid + 1 } else { hi = mid }
        }
        return frames.isEmpty ? nil : frames[max(0, lo - 1)]
    }
}

/// Names a replay after what went wrong, or else the page it shows.
public func replayTitle(events: [ReplayEvent], pageTitle: String?, pageURL: String?, project: String?) -> String {
    if let error = events.last(where: { $0.level == .error }) { return String(error.title.prefix(160)) }
    let url = pageURL.flatMap(URLComponents.init(string:))
    let path = url.map(\.path).flatMap { $0.isEmpty || $0 == "/" ? nil : $0 }
    let candidates = [pageTitle.map(Redactor.redact), path, project, url?.host]
    let name = candidates.lazy.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
    return String((name ?? "Replay").prefix(160))
}

public func formatOffset(_ seconds: Double) -> String {
    let tenths = Int((max(0, seconds) * 10).rounded())
    return String(format: "%02d:%02d.%d", tenths / 600, tenths / 10 % 60, tenths % 10)
}
