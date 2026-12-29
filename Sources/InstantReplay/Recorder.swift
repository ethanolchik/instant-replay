import AppKit
import Observation
import ReplayCore

struct RunSession: Identifiable {
    let id: Int32
    var command: String
    var directory: String
    var exitCode: Int32?
    var name: String { URL(fileURLWithPath: directory).lastPathComponent }
}

/// Holds the rolling buffer and turns it into saved replays.
@MainActor @Observable
final class Recorder {
    enum BrowserState: Equatable { case closed, opening, open }

    private(set) var events: [ReplayEvent] = []
    private(set) var latestFrame: NSImage?
    private(set) var hasFrames = false
    private(set) var sessions: [RunSession] = []
    private(set) var browserState = BrowserState.closed
    private(set) var detectedURL: URL?
    private(set) var pageURL: String?
    @ObservationIgnored private var pageTitle: String?
    /// When the page's server stopped or its window was closed. The last minute before this is kept until recording starts again.
    private(set) var stoppedAt: Date?
    var isPaused = false
    var errorMessage: String?
    var bufferLength: Double = UserDefaults.standard.object(forKey: "bufferLength") as? Double ?? 60 {
        didSet { UserDefaults.standard.set(bufferLength, forKey: "bufferLength") }
    }
    /// Only the recorded browser is captured, so open it as soon as the dev server is ready.
    var opensAutomatically = UserDefaults.standard.object(forKey: "opensAutomatically") as? Bool ?? true {
        didSet { UserDefaults.standard.set(opensAutomatically, forKey: "opensAutomatically") }
    }
    @ObservationIgnored var onSaveRequested: () -> Void = {}
    @ObservationIgnored var onURLDetected: () -> Void = {}

    @ObservationIgnored private var frames: [Frame] = []
    @ObservationIgnored private var browser: ChromeBrowser?
    @ObservationIgnored private var lastSession: RunSession?
    @ObservationIgnored private var pruneTimer: Timer?

    @ObservationIgnored private var pageFailed = false
    @ObservationIgnored private var failedChecks = 0
    @ObservationIgnored private var isChecking = false

    var isActive: Bool { stoppedAt == nil && (browserState == .open || sessions.contains { $0.exitCode == nil }) }
    /// The end of what a replay saved now would hold.
    private var recordedUntil: Date { stoppedAt ?? .now }
    /// How far back a replay saved now would reach.
    var recordedSince: Date? {
        let earliest = [events.first?.time, hasFrames ? frames.first?.time : nil].compactMap { $0 }.min()
        return earliest.map { max($0, recordedUntil.addingTimeInterval(-bufferLength)) }
    }
    var canSave: Bool { !events.isEmpty || hasFrames }

    func start() {
        do { try Paths.prepare() } catch { errorMessage = error.localizedDescription }
        let started = CommandServer.start { [weak self] connection, message in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.receive(connection, message) } }
        }
        if !started { errorMessage = "Instant Replay can't listen for the replay command." }
        pruneTimer = .scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.checkServer()
                self?.prune()
            }
        }
    }

    func openBrowser(_ url: URL) {
        errorMessage = nil
        if let browser, browserState != .closed {
            browser.open(url)
            return
        }
        browserState = .opening
        resumeRecording()
        let id = UUID()
        browserID = id
        let browser = ChromeBrowser { [weak self] update in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.browserID == id else { return }
                    self.receive(update)
                }
            }
        }
        do {
            try browser.launch(url: url)
            self.browser = browser
        } catch {
            browserState = .closed
            errorMessage = error.localizedDescription
        }
    }
    @ObservationIgnored private var browserID: UUID?

    func closeBrowser() { browser?.quit() }

    func clear() {
        events.removeAll()
        frames.removeAll()
        hasFrames = false
        latestFrame = nil
    }

    // MARK: Input

    private func receive(_ connection: Int32, _ message: WireMessage?) {
        guard let message else {
            sessions.removeAll { $0.id == connection }
            forgetURLIfStopped()
            return
        }
        switch message.kind {
        case .hello:
            let session = RunSession(id: connection, command: message.text ?? "", directory: message.cwd ?? "")
            sessions.append(session)
            lastSession = session
            detectedURL = nil
            if browserState == .closed { resumeRecording() }
        case .line:
            guard let text = message.text else { return }
            if let url = LogReader.localURL(in: text), detectedURL == nil {
                detectedURL = url
                if browserState == .closed {
                    if opensAutomatically { openBrowser(url) } else { onURLDetected() }
                } else if stoppedAt != nil, opensAutomatically, LocalServer(url.absoluteString) != LocalServer(pageURL) {
                    // The server came back on another port, so take the stopped page there.
                    browser?.navigate(to: url)
                }
            }
            add(ReplayEvent(time: message.time, kind: .server, level: LogReader.level(of: text), title: text))
        case .exit:
            let code = message.code ?? 0
            if let index = sessions.firstIndex(where: { $0.id == connection }) { sessions[index].exitCode = code }
            forgetURLIfStopped()
            // 130 and 143 are Ctrl-C and a normal stop.
            add(ReplayEvent(time: message.time, kind: .server, level: [0, 130, 143].contains(code) ? .info : .error,
                            title: "Command exited with code \(code)"))
        case .save: onSaveRequested()
        case .open:
            if let text = message.text, let url = Self.url(from: text) { openBrowser(url) }
        }
    }

    private func receive(_ update: BrowserUpdate) {
        switch update {
        case .event(let event):
            if stoppedAt == nil { add(event) }
        case .frame(let frame):
            // Frames before the first page are just the blank tab.
            guard !isPaused, stoppedAt == nil, browserState == .open else { return }
            frames.append(frame)
            hasFrames = true
            latestFrame = NSImage(data: frame.data)
        case .page(let url, let failed):
            if browserState == .opening { browser?.activate() }
            browserState = .open
            if pageURL != url { pageTitle = nil }
            pageURL = url
            pageFailed = failed
        case .pageTitle(let title, let url):
            if url == pageURL { pageTitle = title }
        case .requestFinished(let id, let status, let duration, let error):
            change(id) {
                $0.status = status
                $0.duration = duration
                if let error {
                    $0.level = .error
                    $0.detail = ($0.detail ?? "") + "\n" + error
                } else if let status, status >= 400 { $0.level = .error }
            }
        case .responseBody(let id, let body):
            change(id) { $0.detail = ($0.detail ?? "") + "\n\n" + Redactor.redact(body) }
        case .closed:
            browserState = .closed
            browser = nil
            latestFrame = nil
            if stoppedAt == nil { stoppedAt = .now }
        }
    }

    private func resumeRecording() {
        failedChecks = 0
        if stoppedAt != nil { stoppedAt = nil }
    }

    private func forgetURLIfStopped() {
        if !sessions.contains(where: { $0.exitCode == nil }) { detectedURL = nil }
    }

    /// Stops recording while the page's server is gone, so the last minute isn't replaced by a dead page.
    private func checkServer() {
        guard browserState == .open else { return }
        guard let address = pageURL, let server = LocalServer(address) else {
            resumeRecording()
            return
        }
        guard !isChecking else { return }
        isChecking = true
        Task {
            let isRunning = await Task.detached { server.isRunning() }.value
            isChecking = false
            guard browserState == .open, LocalServer(pageURL) == server else { return }
            if isRunning {
                let wasStopped = stoppedAt != nil
                resumeRecording()
                if wasStopped, pageFailed, let url = URL(string: address) { browser?.navigate(to: url) }
            } else {
                // Tools that restart the server on every change are gone only for a moment.
                failedChecks += 1
                if failedChecks >= 2, stoppedAt == nil { stoppedAt = .now }
            }
        }
    }

    private func add(_ event: ReplayEvent) {
        guard !isPaused else { return }
        // What the command prints as it stops, or about why it did, still belongs in the replay.
        if let stopped = stoppedAt {
            guard browserState == .open else { return }
            stoppedAt = max(stopped, event.time)
        }
        // Command output and browser events arrive separately, so keep them in time order.
        let index = (events.lastIndex { $0.time <= event.time }).map { $0 + 1 } ?? 0
        events.insert(event, at: index)
        if events.count > 6000 { events.removeFirst(1000) }
    }

    private func change(_ id: UUID, _ body: (inout ReplayEvent) -> Void) {
        if let index = events.lastIndex(where: { $0.id == id }) { body(&events[index]) }
    }

    private func prune() {
        guard !isPaused else { return }
        let cutoff = recordedUntil.addingTimeInterval(-bufferLength)
        if let first = events.first, first.time < cutoff { events.removeAll { $0.time < cutoff } }
        // Chrome sends frames only when the page changes, so the last older frame is what was still on screen.
        if let index = frames.lastIndex(where: { $0.time <= cutoff }), index > 0 { frames.removeFirst(index) }
        if browserState == .closed, let last = frames.last, last.time < cutoff {
            frames.removeAll()
            hasFrames = false
            latestFrame = nil
        }
    }

    // MARK: Saving

    func save() async throws -> Replay? {
        guard canSave else { return nil }
        let end = recordedUntil
        let earliest = [events.first?.time, frames.first?.time].compactMap { $0 }.min() ?? end
        let start = max(end.addingTimeInterval(-bufferLength), earliest)
        let events = events.filter { $0.time >= start && $0.time <= end }
        let firstFrame = frames.lastIndex { $0.time <= start } ?? 0
        let frames = Array(frames[min(firstFrame, frames.count)...])

        let session = sessions.last ?? lastSession
        let title = replayTitle(events: events, pageTitle: pageTitle, pageURL: pageURL, project: session?.name)
        let replay = Replay(
            title: title, start: start, end: end, command: session?.command,
            projectPath: session?.directory, pageURL: pageURL, events: events)
        return try await Task.detached(priority: .userInitiated) {
            var replay = replay
            if let directory = replay.projectPath {
                replay.projectPath = Git.root(of: directory) ?? directory
                replay.git = Git.state(in: directory)
            }
            return try ReplayStore.create(replay, frames: frames)
        }.value
    }

    /// Accepts "3000", "localhost:3000" or a full address.
    static func url(from text: String) -> URL? {
        var text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        if Int(text) != nil { text = "localhost:" + text }
        if !text.contains("://") {
            let isLocal = text.hasPrefix("localhost") || text.hasPrefix("127.0.0.1")
            text = (isLocal ? "http://" : "https://") + text
        }
        guard let url = URL(string: text), ["http", "https"].contains(url.scheme ?? ""), url.host != nil else { return nil }
        return url
    }
}
