import Foundation

/// Desktop apps with a coding agent.
public enum AgentApp: String, CaseIterable, Sendable {
    case claude, codex, antigravity

    public var bundleID: String {
        switch self {
        case .claude: "com.anthropic.claudefordesktop"
        case .codex: "com.openai.codex"
        case .antigravity: "com.google.antigravity"
        }
    }

    /// A link that starts a new task with the message filled in but not sent, for apps that support one.
    public func link(prompt: String, project: String?) -> URL? {
        // Stricter than URLComponents, which leaves "+" and ";" for the app to misread.
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        let encode = { (text: String) in text.addingPercentEncoding(withAllowedCharacters: allowed) ?? "" }
        let folder = { (name: String) in project.map { "&\(name)=\(encode($0))" } ?? "" }
        return switch self {
        case .claude: URL(string: "claude://code/new?q=\(encode(prompt))\(folder("folder"))")
        case .codex: URL(string: "codex://new?prompt=\(encode(prompt))\(folder("path"))")
        case .antigravity: nil
        }
    }
}

/// A coding agent running in a terminal.
public struct TerminalAgent: Hashable, Sendable {
    public var name: String
    public var pid: Int32
    /// The terminal device, such as "ttys003".
    public var tty: String

    /// The names of every agent this can recognise.
    public static let allNames = names.values.sorted()

    private static let names = [
        "claude": "Claude Code", "codex": "Codex", "pi": "Pi", "opencode": "OpenCode", "gemini": "Gemini",
        "aider": "Aider", "amp": "Amp", "cursor-agent": "Cursor", "copilot": "Copilot",
    ]
    private static let interpreters: Set<String> = ["node", "bun", "deno", "python", "python3", "Python"]

    /// Finds agents in the output of `ps -axo pid=,ppid=,tty=,stat=,command=`, plus every process's parent.
    public static func parse(_ output: String) -> (agents: [TerminalAgent], parents: [Int32: Int32]) {
        var agents: [TerminalAgent] = []
        var parents: [Int32: Int32] = [:]
        for line in output.split(separator: "\n") {
            let fields = line.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
            guard fields.count == 5, let pid = Int32(fields[0]), let parent = Int32(fields[1]) else { continue }
            parents[pid] = parent
            // "+" marks what a terminal is currently showing, so agents in the background don't count.
            guard fields[2].hasPrefix("ttys"), fields[3].contains("+") else { continue }
            let words = fields[4].split(separator: " ").prefix(2).map { $0.split(separator: "/").last.map(String.init) ?? "" }
            guard let first = words.first else { continue }
            let command = interpreters.contains(first) && words.count > 1 ? words[1] : first
            guard let name = names[command] else { continue }
            agents.append(TerminalAgent(name: name, pid: pid, tty: String(fields[2])))
        }
        // An agent often starts a second copy of itself. Keep the outer one.
        let pids = Set(agents.map(\.pid))
        return (agents.filter { !pids.contains(parents[$0.pid] ?? 0) }, parents)
    }
}
