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
                Image(systemName: "record.circle")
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
                Text("Replays you save appear here.").font(.callout).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).padding()
            }
        }
        .onKeyPress(.return) {
            guard model.renaming == nil, case .replay(let id) = model.selection else { return .ignored }
            model.renaming = id
            return .handled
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
            FrameImage(replay: replay, offset: replay.trimEnd)
                .aspectRatio(contentMode: .fill)
                .frame(width: 52, height: 36)
                .background(.quaternary)
                .clipShape(.rect(cornerRadius: 6))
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
                    Text(replay.title).lineLimit(1).help(replay.title)
                }
                HStack(spacing: 4) {
                    TimelineView(.periodic(from: .now, by: 30)) { _ in
                        Text(replay.end, format: .relative(presentation: .named))
                    }
                    if replay.errorCount > 0 {
                        Text("· \(replay.errorCount) error\(replay.errorCount == 1 ? "" : "s")")
                    }
                }
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
    }
}
