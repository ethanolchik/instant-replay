import SwiftUI

/// The three-dots menu at the end of the toolbar, on every screen.
struct MoreMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Menu("More", systemImage: "ellipsis") {
            if case .replay(let id) = model.selection {
                Button("Rename Replay", systemImage: "pencil") { model.renaming = id }
                Button("Move to Trash", systemImage: "trash", role: .destructive) { model.delete(id) }
                Divider()
            }
            BufferLengthPicker().pickerStyle(.menu)
            Divider()
            SettingsLink { Label("Settings…", systemImage: "gearshape") }
        }
        .menuIndicator(.hidden)
        .help("More options").accessibilityLabel("More")
    }
}

struct BufferLengthPicker: View {
    @Environment(Recorder.self) private var recorder

    var body: some View {
        @Bindable var recorder = recorder
        Picker("Keep the last", systemImage: "clock.arrow.circlepath", selection: $recorder.bufferLength) {
            Text("30 seconds").tag(30.0)
            Text("1 minute").tag(60.0)
            Text("2 minutes").tag(120.0)
            Text("5 minutes").tag(300.0)
        }
    }
}
