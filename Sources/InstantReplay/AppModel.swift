import AppKit
import Observation
import ReplayCore

@MainActor @Observable
final class AppModel {
    enum Selection: Hashable { case live, replay(UUID) }

    let recorder = Recorder()
    let agents = AgentTargets()
    var replays: [Replay] = []
    var selection: Selection? = .live
    var isSaving = false
    var isExporting = false
    var toast: String?
    var renaming: UUID?
    var exportVideo = true
    var exportCode = true
    /// Opens the main window, or brings it forward. Set by the menu bar icon.
    @ObservationIgnored var showWindow: () -> Void = {}
    @ObservationIgnored private let notice = SavedNotice()
    @ObservationIgnored private var toastTask: Task<Void, Never>?

    init() {
        recorder.start()
        replays = ReplayStore.loadAll()
        // Keep the instructions in step with this version of the app.
        if isSkillInstalled { _ = try? AgentSkill.install() }
        recorder.onSaveRequested = { [weak self] in self?.save() }
        recorder.onURLDetected = { [weak self] in
            self?.selection = .live
            self?.showWindow()
        }
        if !HotKey.shared.start({ [weak self] in self?.save() }) {
            recorder.errorMessage = "Another app is using \(HotKey.label). You can pick a different shortcut in Settings."
        }
    }

    func save() {
        guard !isSaving else { return }
        guard recorder.canSave else {
            NSSound.beep()
            if NSApp.isActive { show("Nothing recorded yet") } else {
                notice.show("Nothing recorded yet", detail: "Start a dev server with replay run", symbol: "record.circle") {
                    self.reveal(.live)
                }
            }
            return
        }
        isSaving = true
        NSSound(named: "Pop")?.play()
        Task {
            defer { isSaving = false }
            do {
                guard let replay = try await recorder.save() else { return }
                replays.insert(replay, at: 0)
                if NSApp.isActive {
                    reveal(.replay(replay.id))
                } else {
                    // Saving from another app shouldn't pull the user out of it.
                    let image = replay.frames.last.flatMap {
                        NSImage(contentsOf: ReplayStore.folder(for: replay.id).appendingPathComponent($0.file))
                    }
                    notice.show("Replay saved", detail: replay.title, image: image, symbol: "checkmark.circle") {
                        self.reveal(.replay(replay.id))
                    }
                }
            } catch {
                recorder.errorMessage = "The replay couldn't be saved. \(error.localizedDescription)"
                if !NSApp.isActive {
                    notice.show("Replay not saved", detail: "Click to see why", symbol: "exclamationmark.triangle") {
                        self.reveal(.live)
                    }
                }
            }
        }
    }

    private func reveal(_ selection: Selection) {
        self.selection = selection
        showWindow()
        NSApp.activate()
    }

    func update(_ id: UUID, _ change: (inout Replay) -> Void) {
        guard let index = replays.firstIndex(where: { $0.id == id }) else { return }
        change(&replays[index])
        do { try ReplayStore.save(replays[index]) } catch { recorder.errorMessage = error.localizedDescription }
    }

    func finishRenaming(_ id: UUID, to title: String) {
        guard renaming == id else { return }
        renaming = nil
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !title.isEmpty { update(id) { $0.title = title } }
    }

    func delete(_ id: UUID) {
        do {
            try FileManager.default.trashItem(at: ReplayStore.folder(for: id), resultingItemURL: nil)
            if selection == .replay(id) { selection = .live }
            replays.removeAll { $0.id == id }
        } catch { recorder.errorMessage = error.localizedDescription }
    }

    func copyForAgent(_ replay: Replay) {
        export(replay) { folder in
            self.copy(Exporter.prompt(for: replay, in: folder))
            self.show(replay.problem == nil && replay.errorCount == 0
                ? "Prompt copied. Say what went wrong to help your agent find it"
                : "Prompt copied. Paste it into your coding agent")
        }
    }

    /// The replay being looked at, or else the newest one.
    var currentReplay: Replay? {
        if case .replay(let id) = selection { return replays.first { $0.id == id } }
        return replays.first
    }

    func send(_ replay: Replay, to target: AgentTarget) {
        export(replay) { folder in
            let prompt = Exporter.prompt(for: replay, in: folder)
            switch target.kind {
            case .app(let app):
                guard let link = app.link(prompt: prompt, project: replay.projectPath) else {
                    self.copyToPaste(prompt, in: target)
                    return
                }
                NSWorkspace.shared.open([link], withApplicationAt: target.appURL, configuration: .init()) { _, error in
                    guard let error else { return }
                    let message = error.localizedDescription
                    Task { @MainActor in self.recorder.errorMessage = "\(target.name) couldn't be opened. \(message)" }
                }
            case .terminal(let agent, _):
                // One line, because a terminal could treat each line of the full message as a separate one.
                let file = folder.appendingPathComponent("PROMPT.md")
                do { try prompt.write(to: file, atomically: true, encoding: .utf8) } catch {
                    self.recorder.errorMessage = error.localizedDescription
                    return
                }
                let line = "Read \"\(file.path)\" and do what it says."
                if TerminalTyping.send(line, to: agent, in: target.bundleID) { return }
                self.copyToPaste(line, in: target)
            }
        }
    }

    /// For agents that can't be handed the message directly.
    private func copyToPaste(_ text: String, in target: AgentTarget) {
        copy(text)
        NSWorkspace.shared.openApplication(at: target.appURL, configuration: .init())
        notice.show("Press ⌘V in \(target.name)", detail: "The message is copied", symbol: "doc.on.clipboard") {}
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func showInFinder(_ replay: Replay) {
        export(replay) { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
    }

    private func export(_ replay: Replay, then finish: @escaping (URL) -> Void) {
        guard !isExporting else { return }
        isExporting = true
        let options = ExportOptions(video: exportVideo, codeChanges: exportCode)
        Task {
            defer { isExporting = false }
            do {
                finish(try await Task.detached { try await Exporter.export(replay, options: options) }.value)
            } catch {
                recorder.errorMessage = "The replay couldn't be exported. \(error.localizedDescription)"
            }
        }
    }

    func show(_ message: String) {
        toastTask?.cancel()
        toast = message
        toastTask = Task {
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { toast = nil }
        }
    }

    // MARK: Command-line tool

    static var bundledCommand: URL { Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/replay") }
    private(set) var isCommandInstalled = AppModel.checkCommand()

    private static func checkCommand() -> Bool {
        ["/opt/homebrew/bin/replay", "/usr/local/bin/replay"].contains {
            URL(fileURLWithPath: $0).resolvingSymlinksInPath().path == bundledCommand.resolvingSymlinksInPath().path
        }
    }

    /// Whether coding agents have been told how to look up replays.
    private(set) var isSkillInstalled = AgentSkill.isInstalled()

    func setSkillInstalled(_ isOn: Bool) {
        do {
            if isOn { try AgentSkill.install() } else { try AgentSkill.remove() }
            if isOn && !isCommandInstalled { installCommand() }
        } catch { recorder.errorMessage = error.localizedDescription }
        isSkillInstalled = AgentSkill.isInstalled()
    }

    func installCommand() {
        let manager = FileManager.default
        for directory in ["/opt/homebrew/bin", "/usr/local/bin"] where manager.isWritableFile(atPath: directory) {
            let link = directory + "/replay"
            if let target = try? manager.destinationOfSymbolicLink(atPath: link) {
                // Only replace a link that points at another copy of this app.
                guard target.hasSuffix("Contents/Helpers/replay") else { continue }
                try? manager.removeItem(atPath: link)
            }
            if (try? manager.createSymbolicLink(atPath: link, withDestinationPath: Self.bundledCommand.path)) != nil {
                isCommandInstalled = true
                show("The replay command is ready")
                return
            }
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(
            "sudo mkdir -p /usr/local/bin && sudo ln -s '\(Self.bundledCommand.path)' /usr/local/bin/replay", forType: .string)
        show("Install command copied. Run it in Terminal")
    }
}
