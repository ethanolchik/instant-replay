import ReplayCore
import SwiftUI

@main
struct InstantReplayApp: App {
    @State private var model = AppModel()

    var body: some Scene {
        Window("Instant Replay", id: "main") {
            RootView().environment(model).environment(model.recorder)
        }
        .defaultSize(width: 1320, height: 820)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Save Replay") { model.save() }.keyboardShortcut("s")
                Button("Rename Replay") {
                    if case .replay(let id) = model.selection { model.renaming = id }
                }
                .keyboardShortcut("r")
                .disabled(model.selection == .live || model.selection == nil)
            }
        }

        MenuBarExtra {
            MenuContent().environment(model).environment(model.recorder)
        } label: {
            MenuIcon().environment(model).environment(model.recorder)
        }

        Settings { SettingsView().environment(model).environment(model.recorder) }
    }
}

private struct MenuIcon: View {
    @Environment(AppModel.self) private var model
    @Environment(Recorder.self) private var recorder
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(systemName: recorder.isPaused ? "pause.circle" : recorder.isActive ? "record.circle.fill" : "record.circle")
            // The icon always exists, unlike the main window, which may have been closed since launch.
            .onAppear { model.showWindow = { openWindow(id: "main") } }
    }
}

struct MenuContent: View {
    @Environment(AppModel.self) private var model
    @Environment(Recorder.self) private var recorder
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var recorder = recorder
        Button("Save Last \(Int(recorder.bufferLength)) Seconds   \(HotKey.label)") {
            model.save()
        }.disabled(!recorder.canSave)
        Toggle("Pause Recording", isOn: $recorder.isPaused)
        Divider()
        if let url = recorder.detectedURL, recorder.browserState == .closed {
            Button("Open \(url.host() ?? "")\(url.port.map { ":\($0)" } ?? "")") { recorder.openBrowser(url) }
        }
        Button("Show Instant Replay") { openWindow(id: "main"); NSApp.activate() }
        SettingsLink()
        Divider()
        Button("Quit Instant Replay") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Recorder.self) private var recorder

    var body: some View {
        @Bindable var recorder = recorder
        Form {
            BufferLengthPicker().labelStyle(.titleOnly)
            Toggle("Open the recorded browser when a dev server starts", isOn: $recorder.opensAutomatically)
            LabeledContent("Save shortcut") { ShortcutRecorder() }
            LabeledContent("replay command") {
                if model.isCommandInstalled { Text("Installed") } else { Button("Install") { model.installCommand() } }
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize()
    }
}
