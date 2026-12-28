import ReplayCore
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(Recorder.self) private var recorder
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            Sidebar().navigationSplitViewColumnWidth(min: 210, ideal: 250, max: 340)
        } detail: {
            switch model.selection {
            case .replay(let id):
                if let replay = model.replays.first(where: { $0.id == id }) {
                    ReplayView(replay: replay).id(id)
                } else { LiveView() }
            default: LiveView()
            }
        }
        .frame(minWidth: 900, minHeight: 560)
        .overlay(alignment: .top) {
            if let toast = model.toast {
                Label(toast, systemImage: "checkmark.circle.fill")
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: model.toast)
        .alert("Something went wrong", isPresented: Binding(
            get: { recorder.errorMessage != nil }, set: { if !$0 { recorder.errorMessage = nil } })) {
            Button("OK") {}
        } message: { Text(recorder.errorMessage ?? "") }
        .onAppear { model.showWindow = { openWindow(id: "main") } }
    }
}

private struct Sidebar: View {
    @Environment(AppModel.self) private var model
    @Environment(Recorder.self) private var recorder

    var body: some View {
        @Bindable var model = model
        List(selection: $model.selection) {
            Label {
                Text("Live")
            } icon: {
                Image(systemName: "record.circle.fill")
                    .foregroundStyle(recorder.isActive && !recorder.isPaused ? .red : .secondary)
            }
            .tag(AppModel.Selection.live)

            if !model.replays.isEmpty {
                Section("Replays") {
                    ForEach(model.replays) { replay in
                        ReplayRow(replay: replay)
                            .tag(AppModel.Selection.replay(replay.id))
                            .contextMenu {
                                Button("Rename") { model.renaming = replay.id }
                                Divider()
                                Button("Copy for Agent") { model.copyForAgent(replay) }
                                Button("Show in Finder") { model.showInFinder(replay) }
                                Divider()
                                Button("Move to Trash", role: .destructive) { model.delete(replay.id) }
                            }
                    }
                }
            }
        }
        .overlay {
            if model.replays.isEmpty {
                ContentUnavailableView("No Replays Yet", systemImage: "film.stack", description: Text("Replays you save appear here."))
            }
        }
        .onDeleteCommand { if case .replay(let id) = model.selection { model.delete(id) } }
    }
}

private struct ReplayRow: View {
    let replay: Replay
    @Environment(AppModel.self) private var model
    @State private var draft = ""
    @FocusState private var isEditing: Bool

    var body: some View {
        HStack(spacing: 10) {
            FrameImage(replay: replay, offset: replay.trimEnd, maxPixels: 200)
                .aspectRatio(contentMode: .fill)
                .frame(width: 60, height: 40)
                .background(.quaternary)
                .clipShape(.rect(cornerRadius: 7))
                .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(.primary.opacity(0.1), lineWidth: 1) }
            VStack(alignment: .leading, spacing: 2) {
                if model.renaming == replay.id {
                    TextField("Name", text: $draft)
                        .textFieldStyle(.plain).focused($isEditing)
                        .onAppear { draft = replay.title; isEditing = true }
                        .onSubmit { model.finishRenaming(replay.id, to: draft) }
                        .onExitCommand { model.renaming = nil }
                        .onChange(of: isEditing) { _, editing in
                            if !editing { model.finishRenaming(replay.id, to: draft) }
                        }
                } else {
                    Text(replay.title).fontWeight(.medium).lineLimit(1).help(replay.title)
                }
                HStack(spacing: 4) {
                    TimelineView(.periodic(from: .now, by: 30)) { _ in
                        Text(replay.end, format: .relative(presentation: .named))
                    }
                    if replay.errorCount > 0 {
                        Text("·")
                        Text("\(replay.errorCount) error\(replay.errorCount == 1 ? "" : "s")").foregroundStyle(.red)
                    }
                }
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }
}
