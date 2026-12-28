import Foundation

/// Finding a replay from the command line.
extension ReplayStore {
    /// Replays recorded in the project that contains `directory`, or in a project inside it.
    public static func inProject(_ replays: [Replay], directory: String) -> [Replay] {
        let here = resolved(directory)
        return replays.filter { replay in
            guard let project = replay.projectPath.map(resolved) else { return false }
            return here == project || here.hasPrefix(project + "/") || project.hasPrefix(here + "/")
        }
    }

    /// Replays whose id starts with `id`. More than one means it needs more characters.
    public static func matching(_ replays: [Replay], id: String) -> [Replay] {
        id.isEmpty ? [] : replays.filter { $0.id.uuidString.lowercased().hasPrefix(id.lowercased()) }
    }

    private static func resolved(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().path
    }
}

extension Replay {
    public var shortID: String { String(id.uuidString.prefix(8)).lowercased() }

    /// One line for `replay list`.
    public func summary(now: Date = .now) -> String {
        let ago = RelativeDateTimeFormatter()
        ago.locale = Locale(identifier: "en_US")
        let project = projectPath.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "no project"
        let what = (problem ?? title).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let errors = errorCount == 0 ? "" : "  (\(errorCount) error\(errorCount == 1 ? "" : "s"))"
        return "\(shortID)  \(ago.localizedString(for: end, relativeTo: now))  \(project)  \(what)\(errors)"
    }
}
