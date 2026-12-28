import Foundation

public enum Git {
    static func run(_ arguments: [String], in directory: String, limit: Int = 512_000) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", directory] + arguments
        var environment = ProcessInfo.processInfo.environment
        environment["GIT_OPTIONAL_LOCKS"] = "0"
        process.environment = environment
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        let text = String(decoding: data.prefix(limit), as: UTF8.self)
        return data.count > limit ? text + "\n[truncated]\n" : text
    }

    public static func root(of directory: String) -> String? {
        run(["rev-parse", "--show-toplevel"], in: directory)?.trimmingCharacters(in: .newlines)
    }

    public static func state(in directory: String) -> GitState? {
        guard let commit = run(["rev-parse", "HEAD"], in: directory) else { return nil }
        let branch = run(["branch", "--show-current"], in: directory) ?? ""
        let diff = run(["diff", "HEAD", "--no-ext-diff", "--no-textconv", "--no-color"], in: directory) ?? ""
        let untracked = run(["ls-files", "--others", "--exclude-standard"], in: directory) ?? ""
        return GitState(
            branch: branch.trimmingCharacters(in: .newlines),
            commit: commit.trimmingCharacters(in: .newlines),
            diff: Redactor.redact(diff),
            untracked: Array(untracked.split(separator: "\n").map(String.init).prefix(200)))
    }

    /// Keeps exported replays out of commits without touching the project's own .gitignore.
    static func excludeReplays(in root: String) {
        guard let path = run(["rev-parse", "--git-path", "info/exclude"], in: root)?
            .trimmingCharacters(in: .newlines) else { return }
        let url = URL(fileURLWithPath: path, relativeTo: URL(fileURLWithPath: root, isDirectory: true))
        let existing = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        guard !existing.split(separator: "\n").contains(".replay/") else { return }
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let separator = existing.isEmpty || existing.hasSuffix("\n") ? "" : "\n"
        try? (existing + separator + ".replay/\n").write(to: url, atomically: true, encoding: .utf8)
    }
}
