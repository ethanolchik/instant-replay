import AppKit
import Carbon.HIToolbox
import Observation
import SwiftUI

struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
    var key: String

    static let standard = Shortcut(keyCode: UInt32(kVK_ANSI_R), modifiers: UInt32(controlKey | optionKey), key: "R")

    var label: String {
        [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
            .filter { modifiers & UInt32($0.0) != 0 }.map(\.1).joined() + key
    }

    private static let named: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]

    init(keyCode: UInt32, modifiers: UInt32, key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key
    }

    /// Returns nil unless the keys include ⌃, ⌥ or ⌘. Otherwise normal typing would trigger the shortcut.
    init?(_ event: NSEvent) {
        let flags = event.modifierFlags
        guard !flags.isDisjoint(with: [.control, .option, .command]) else { return nil }
        // Without modifiers applied, so ⌥R reads as R and not ®.
        guard let key = Self.named[Int(event.keyCode)] ?? event.characters(byApplyingModifiers: [])?.uppercased(),
              !key.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters)).isEmpty else { return nil }
        var modifiers = 0
        if flags.contains(.control) { modifiers |= controlKey }
        if flags.contains(.option) { modifiers |= optionKey }
        if flags.contains(.shift) { modifiers |= shiftKey }
        if flags.contains(.command) { modifiers |= cmdKey }
        self.init(keyCode: UInt32(event.keyCode), modifiers: UInt32(modifiers), key: key)
    }
}

/// The global save shortcut. This API needs no Accessibility permission.
@MainActor @Observable
final class HotKey {
    static let shared = HotKey()

    private(set) var shortcut: Shortcut
    static var label: String { shared.shortcut.label }
    @ObservationIgnored private var action: () -> Void = {}
    @ObservationIgnored private var reference: EventHotKeyRef?

    private init() {
        let saved = UserDefaults.standard.data(forKey: "shortcut")
        shortcut = saved.flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) } ?? .standard
    }

    func start(_ action: @escaping () -> Void) -> Bool {
        self.action = action
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated { HotKey.shared.action() }
            return noErr
        }, 1, &type, nil, nil)
        return resume()
    }

    /// Stops listening, so the current keys can be typed into the recorder.
    func pause() {
        if let reference { UnregisterEventHotKey(reference) }
        reference = nil
    }

    @discardableResult
    func resume() -> Bool {
        pause()
        return RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, EventHotKeyID(signature: 0x52504C59, id: 1),
                                   GetApplicationEventTarget(), 0, &reference) == noErr
    }

    /// Switches to a new shortcut, or keeps the old one and returns false if macOS refuses it.
    func change(to new: Shortcut) -> Bool {
        let old = shortcut
        shortcut = new
        guard resume() else {
            shortcut = old
            resume()
            return false
        }
        UserDefaults.standard.set(try? JSONEncoder().encode(new), forKey: "shortcut")
        return true
    }
}

/// Click it, then press the keys you want.
struct ShortcutRecorder: View {
    @State private var monitor: Any?
    @State private var problem: String?
    private var hotKey: HotKey { .shared }

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack {
                if hotKey.shortcut != .standard && monitor == nil {
                    Button("Reset") { finish(with: .standard) }.buttonStyle(.link)
                }
                Button(monitor == nil ? HotKey.label : "Press new shortcut…") { monitor == nil ? record() : stop() }
                    .help(monitor == nil ? "Click to change" : "Press Escape to cancel")
            }
            if let problem { Text(problem).font(.caption).foregroundStyle(.red) }
        }
        .onDisappear(perform: stop)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in stop() }
    }

    private func record() {
        problem = nil
        hotKey.pause()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if Int(event.keyCode) == kVK_Escape && event.modifierFlags.isDisjoint(with: [.control, .option, .command]) {
                stop()
            } else if let shortcut = Shortcut(event) {
                finish(with: shortcut)
            } else {
                problem = "Include ⌃, ⌥ or ⌘"
            }
            return nil
        }
    }

    private func finish(with shortcut: Shortcut) {
        problem = hotKey.change(to: shortcut) ? nil : "\(shortcut.label) is already in use"
        stop()
    }

    private func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        hotKey.resume()
    }
}
