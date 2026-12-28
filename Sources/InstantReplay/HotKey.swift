import Carbon.HIToolbox

/// A global shortcut, Control-Option-R. This API needs no Accessibility permission.
@MainActor
enum HotKey {
    static let label = "⌃⌥R"
    private static var action: () -> Void = {}
    private static var reference: EventHotKeyRef?

    static func register(_ action: @escaping () -> Void) -> Bool {
        self.action = action
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated { HotKey.action() }
            return noErr
        }, 1, &type, nil, nil)
        return RegisterEventHotKey(
            UInt32(kVK_ANSI_R), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x52504C59, id: 1),
            GetApplicationEventTarget(), 0, &reference) == noErr
    }
}
