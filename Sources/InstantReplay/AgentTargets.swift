import AppKit
import Observation
import ReplayCore

/// Somewhere a replay can be sent.
struct AgentTarget: Identifiable, Hashable {
    enum Kind: Hashable {
        case app(AgentApp)
        case terminal(TerminalAgent, folder: String?)
    }

    let kind: Kind
    let name: String
    /// The app to bring forward: the agent itself, or the terminal it runs in.
    let bundleID: String
    let appURL: URL
    let isRunning: Bool

    var id: String {
        switch kind {
        case .app(let app): app.rawValue
        case .terminal(let agent, _): agent.tty
        }
    }
    /// What the preferred agent setting stores. Terminal agents are known by name, since their tab changes each time.
    var preference: String {
        switch kind {
        case .app(let app): app.rawValue
        case .terminal(let agent, _): Self.terminalPreference(agent.name)
        }
    }
    static func terminalPreference(_ name: String) -> String { "terminal:\(name)" }

    var menuName: String {
        if case .terminal = kind { return "\(name) in \(appURL.deletingPathExtension().lastPathComponent)" }
        return name
    }
}

/// Keeps track of which coding agents are open, with the most recently used first.
@MainActor @Observable
final class AgentTargets {
    private(set) var all: [AgentTarget] = []
    /// The agent chosen in Settings, or empty to use whichever was used last.
    var preferred = UserDefaults.standard.string(forKey: "preferredAgent") ?? "" {
        didSet { UserDefaults.standard.set(preferred, forKey: "preferredAgent") }
    }
    @ObservationIgnored private var recent: [String] = []

    init() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let id = app?.bundleIdentifier
            MainActor.assumeIsolated {
                guard let self, let id else { return }
                if id != Bundle.main.bundleIdentifier {
                    self.recent.removeAll { $0 == id }
                    self.recent.insert(id, at: 0)
                }
                self.refresh()
            }
        }
        refresh()
    }

    /// The agent the main button sends to: the first that's open, or the preferred one even if its app isn't open yet.
    func main(for project: String?) -> AgentTarget? {
        ordered(for: project).first { $0.isRunning || $0.preference == preferred }
    }

    /// The preferred agent first, then the most recently used. One working in the replay's own project wins when
    /// several share a terminal app.
    func ordered(for project: String?) -> [AgentTarget] {
        func rank(_ index: Int, _ target: AgentTarget) -> (Int, Int, Int, Int, Int) {
            let isInProject = if case .terminal(_, let folder) = target.kind { folder != nil && folder == project } else { false }
            return (target.preference == preferred ? 0 : 1, target.isRunning ? 0 : 1, recent.firstIndex(of: target.bundleID) ?? .max, isInProject ? 0 : 1, index)
        }
        return all.enumerated().sorted { rank($0.offset, $0.element) < rank($1.offset, $1.element) }.map(\.element)
    }

    func refresh() {
        Task {
            let (agents, parents) = await Task.detached { TerminalAgent.parse(Self.processes()) }.value
            var found = agents.compactMap { agent -> AgentTarget? in
                var pid = agent.pid
                while let parent = parents[pid], parent > 1 {
                    pid = parent
                    if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular,
                       let id = app.bundleIdentifier, let url = app.bundleURL {
                        return AgentTarget(kind: .terminal(agent, folder: Self.folder(of: agent.pid)), name: agent.name,
                                           bundleID: id, appURL: url, isRunning: true)
                    }
                }
                return nil
            }
            found += AgentApp.allCases.compactMap { app in
                guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.bundleID) else { return nil }
                return AgentTarget(kind: .app(app), name: url.deletingPathExtension().lastPathComponent, bundleID: app.bundleID,
                                   appURL: url, isRunning: !NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleID).isEmpty)
            }
            if found != all { all = found }
        }
    }

    nonisolated static func processes() -> String {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/ps")
        process.arguments = ["-axo", "pid=,ppid=,tty=,stat=,command="]
        process.standardOutput = pipe
        guard (try? process.run()) != nil else { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }

    private static func folder(of pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        return withUnsafeBytes(of: info.pvi_cdir.vip_path) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
    }
}

/// Types a line into the exact terminal tab an agent is running in.
@MainActor
enum TerminalTyping {
    static func send(_ line: String, to agent: TerminalAgent, in bundleID: String) -> Bool {
        // The agent may have quit since it was found, and its tab would then be a plain shell.
        guard TerminalAgent.parse(AgentTargets.processes()).agents.contains(agent) else { return false }
        let text = line.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let source: String
        switch bundleID {
        case "com.apple.Terminal":
            source = """
                tell application "Terminal"
                    repeat with w in windows
                        repeat with t in tabs of w
                            if tty of t is "/dev/\(agent.tty)" then
                                do script "\(text)" in t
                                set selected of t to true
                                set index of w to 1
                                activate
                                return true
                            end if
                        end repeat
                    end repeat
                end tell
                return false
                """
        case "com.googlecode.iterm2":
            source = """
                tell application "iTerm2"
                    repeat with w in windows
                        repeat with t in tabs of w
                            repeat with s in sessions of t
                                if tty of s is "/dev/\(agent.tty)" then
                                    tell s to write text "\(text)"
                                    select w
                                    select t
                                    select s
                                    activate
                                    return true
                                end if
                            end repeat
                        end repeat
                    end repeat
                end tell
                return false
                """
        default: return false
        }
        var error: NSDictionary?
        return NSAppleScript(source: source)?.executeAndReturnError(&error).booleanValue ?? false
    }
}
