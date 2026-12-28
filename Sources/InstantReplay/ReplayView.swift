import Combine
import ReplayCore
import SwiftUI

struct ReplayView: View {
    let replay: Replay
    @Environment(AppModel.self) private var model
    @Environment(Recorder.self) private var recorder
    @State private var time = 0.0
    @State private var isPlaying = false
    @State private var filter = EventFilter.all
    @State private var selected: UUID?
    @FocusState private var isDescribing: Bool
    @State private var dictation = Dictation()
    private let ticker = Timer.publish(every: 1 / 30, on: .main, in: .common).autoconnect()

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                if replay.frames.isEmpty { noVideo } else {
                    Stage(address: displayAddress(address(at: time))) { FrameImage(replay: replay, offset: time) }
                        .frame(minWidth: 300, maxWidth: .infinity, maxHeight: .infinity)
                }
                Divider()
                timeline.frame(minWidth: 320, maxWidth: 440, maxHeight: .infinity)
            }
            controls
        }
        .navigationTitle(replay.title)
        .navigationSubtitle(subtitle)
        .toolbar {
            ToolbarItem {
                Menu("Include", systemImage: "slider.horizontal.3") {
                    Toggle("Video and screenshots", isOn: $model.exportVideo)
                    Toggle("Uncommitted code changes", isOn: $model.exportCode)
                }
                .help("Choose what goes in the export")
            }
            ToolbarItem {
                Button("Show in Finder", systemImage: "folder") { model.showInFinder(replay) }
                    .help("Export and show the folder").disabled(model.isExporting)
            }
            ToolbarSpacer(.fixed)
            ToolbarItem {
                SendButton(replay: replay)
            }
            ToolbarSpacer(.fixed)
            ToolbarItem { MoreMenu() }
        }
        .onAppear {
            // Open on the moment that went wrong, or else on what was showing when the replay was saved.
            let error = replay.events.last { $0.level == .error && !replay.hidden.contains($0.id) }
            selected = error?.id
            time = error.map(replay.offset) ?? replay.trimEnd
        }
        .onReceive(ticker) { _ in
            guard isPlaying else { return }
            time += 1 / 30
            if time >= replay.trimEnd { time = replay.trimEnd; isPlaying = false }
        }
    }

    /// The page that was showing at a moment.
    private func address(at time: Double) -> String? {
        let visits = replay.events.filter { $0.kind == .navigation }
        return (visits.last { replay.offset(of: $0) <= time + 0.01 } ?? visits.first)?.detail ?? replay.pageURL
    }

    private var noVideo: some View {
        VStack(spacing: 14) {
            Image(systemName: "video.slash").font(.system(size: 44, weight: .light)).foregroundStyle(.secondary)
            Text("This replay has no video").font(.title2.weight(.semibold))
            Text("The page wasn't open in the recorded browser, so only server output was saved. Pages in your usual browser aren't recorded.")
                .foregroundStyle(.secondary).frame(width: 320)
            if let url = recorder.detectedURL, recorder.browserState == .closed {
                Button("Open Recorded Browser") { recorder.openBrowser(url); model.selection = .live }
                    .buttonStyle(.glassProminent).controlSize(.large)
            }
        }
        .multilineTextAlignment(.center)
        .frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity)
    }

    private var subtitle: String {
        var parts = [replay.end.formatted(date: .abbreviated, time: .shortened)]
        if let path = replay.projectPath { parts.append(URL(fileURLWithPath: path).lastPathComponent) }
        if let branch = replay.git?.branch, !branch.isEmpty { parts.append(branch) }
        return parts.joined(separator: " · ")
    }

    private func jump(to event: ReplayEvent) {
        isPlaying = false
        time = min(max(replay.offset(of: event), 0), replay.duration)
    }

    /// Only the person who saw the bug can say what it was, so this leads the message to the agent.
    private var problem: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("What went wrong?").font(.headline)
            // Top-aligned so the button stays under the pointer when dictated text wraps.
            HStack(alignment: .top, spacing: 8) {
                TextField("What went wrong?", text: Binding(
                    get: { replay.note ?? "" },
                    set: { text in
                        guard text != replay.note ?? "" else { return }
                        // Typing takes over from dictation.
                        dictation.cancel()
                        setNote(text)
                    }
                ), prompt: Text(dictation.isListening ? "Listening…" : "For example, the slider jumps back to the start"), axis: .vertical)
                    .labelsHidden().textFieldStyle(.plain).lineLimit(1...4)
                    .focused($isDescribing)
                    .onSubmit { isDescribing = false }
                    .padding(.vertical, 9)
                Button(dictation.isOn ? "Stop Dictating" : "Dictate", systemImage: dictation.isOn ? "waveform" : "mic.fill", action: dictate)
                    .labelStyle(.iconOnly).buttonStyle(.plain)
                    .symbolEffect(.variableColor.iterative, isActive: dictation.isListening)
                    .contentTransition(.symbolEffect(.replace))
                    .foregroundStyle(dictation.isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
                    .frame(width: 26, height: 26)
                    .background(dictation.isOn ? AnyShapeStyle(.red) : AnyShapeStyle(.clear), in: .circle)
                    .contentShape(.circle)
                    .padding(.vertical, 4)
                    .help(dictation.isOn ? "Stop dictating" : "Say it instead of typing")
            }
            .padding(.leading, 12).padding(.trailing, 5)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10).strokeBorder(.tint, lineWidth: 2).opacity(isDescribing ? 1 : 0)
            }
        }
        .padding(16)
        .onDisappear { dictation.stop() }
    }

    private func setNote(_ text: String) {
        model.update(replay.id) { $0.note = text.isEmpty ? nil : text }
    }

    private func dictate() {
        if dictation.isOn { return dictation.stop() }
        dictation.start(after: replay.note ?? "", onText: setNote) { recorder.errorMessage = $0 }
    }

    private var timeline: some View {
        let events = replay.events.filter(filter.includes)
        let current = events.last { replay.offset(of: $0) <= time + 0.01 }?.id
        return VStack(spacing: 0) {
            problem
            Divider()
            HStack {
                FilterMenu(filter: $filter)
                Spacer()
                if !replay.hidden.isEmpty {
                    Button("Show \(replay.hidden.count) Removed") { model.update(replay.id) { $0.hidden = [] } }
                        .buttonStyle(.link)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            Divider()
            ScrollViewReader { proxy in
                List(timed(events) { formatOffset(replay.offset(of: $0)) }, id: \.event.id, selection: $selected) { item in
                    let event = item.event
                    let isHidden = replay.hidden.contains(event.id)
                    let offset = replay.offset(of: event)
                    EventRow(event: event, time: item.time,
                             isDimmed: isHidden || offset < replay.trimStart || offset > replay.trimEnd)
                        .strikethrough(isHidden)
                        .listRowSeparator(.hidden)
                        .contextMenu {
                            Button(isHidden ? "Include in Export" : "Remove from Export") { toggleHidden(event.id) }
                            Button("Copy") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(event.detail ?? event.title, forType: .string)
                            }
                        }
                }
                .listStyle(.plain)
                .onDeleteCommand { if let selected { toggleHidden(selected) } }
                .onChange(of: selected) { _, id in
                    if let event = replay.events.first(where: { $0.id == id }) { jump(to: event) }
                }
                .onChange(of: current) { _, id in
                    if isPlaying, let id { withAnimation(.smooth) { proxy.scrollTo(id, anchor: .center) } }
                }
                .task {
                    // The details pane shrinks the list just after it appears, so scroll once that has settled.
                    try? await Task.sleep(for: .milliseconds(80))
                    if let selected { proxy.scrollTo(selected, anchor: .bottom) }
                }
            }
            if let event = replay.events.first(where: { $0.id == selected }), let detail = event.detail {
                Divider()
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        EventIcon(event: event)
                        Text("Details").font(.headline)
                        Spacer()
                        Button("Copy", systemImage: "doc.on.doc") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(detail, forType: .string)
                            model.show("Copied")
                        }
                        .labelStyle(.iconOnly).buttonStyle(.borderless).help("Copy details")
                    }
                    .padding(.horizontal, 16).padding(.top, 12)
                    ScrollView {
                        Text(detail).font(.system(size: 11.5, design: .monospaced)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 10)
                    }
                }
                .frame(height: 180)
                .background(.background.secondary)
            }
        }
    }

    private func toggleHidden(_ id: UUID) {
        model.update(replay.id) { if $0.hidden.remove(id) == nil { $0.hidden.insert(id) } }
    }

    /// Space plays the replay, except while it's needed for typing.
    private var isTyping: Bool { isDescribing || model.renaming != nil }

    private var controls: some View {
        HStack(spacing: 16) {
            Button {
                if !isPlaying && (time >= replay.trimEnd - 0.05 || time < replay.trimStart) { time = replay.trimStart }
                isPlaying.toggle()
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill").font(.title2).frame(width: 40, height: 40)
                    .contentTransition(.symbolEffect(.replace)).contentShape(.circle)
            }
            .buttonStyle(.plain).keyboardShortcut(isTyping ? nil : KeyboardShortcut(.space, modifiers: []))
            .accessibilityLabel(isPlaying ? "Pause" : "Play")
            Scrubber(replay: replay, time: $time, onScrub: { isPlaying = false }) { start, end in
                model.update(replay.id) { $0.trimStart = start; $0.trimEnd = end }
            }
            VStack(alignment: .trailing, spacing: 1) {
                Text(formatOffset(time)).fontWeight(.medium)
                Text(formatOffset(replay.duration)).foregroundStyle(.secondary)
            }
            .font(.callout.monospacedDigit()).frame(width: 56, alignment: .trailing)
        }
        .padding(.leading, 12).padding(.trailing, 18).padding(.vertical, 10)
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
        .padding([.horizontal, .bottom], 14).padding(.top, 10)
    }
}

/// A filmstrip of the recording with a mark for each event, a playhead and draggable trim handles.
private struct Scrubber: View {
    let replay: Replay
    @Binding var time: Double
    let onScrub: () -> Void
    let onTrim: (Double, Double) -> Void
    @State private var trim: (start: Double, end: Double)?
    private let handle = 11.0
    private let lane = 12.0
    private let strip = 44.0

    var body: some View {
        GeometryReader { geometry in
            let track = max(1, geometry.size.width - handle * 2)
            let duration = max(replay.duration, 0.1)
            let start = trim?.start ?? replay.trimStart, end = trim?.end ?? replay.trimEnd
            let x = { (t: Double) in handle + t / duration * track }
            let t = { (x: Double) in min(max((x - handle) / track * duration, 0), duration) }

            VStack(spacing: 0) {
                Canvas { context, size in
                    // Errors are drawn last so they are never covered.
                    let events = replay.events.filter { !replay.hidden.contains($0.id) }
                    for event in events.filter({ $0.level != .error }) + events.filter({ $0.level == .error }) {
                        let isError = event.level == .error
                        let width = isError ? 7.0 : 4.0
                        let rect = CGRect(x: x(replay.offset(of: event)) - width / 2, y: (size.height - 4 - width) / 2, width: width, height: width)
                        context.fill(Path(ellipseIn: rect), with: .color(event.tint.opacity(isError ? 1 : 0.7)))
                    }
                }
                .frame(height: lane)
                ZStack(alignment: .topLeading) {
                    film(track: track, duration: duration).padding(.horizontal, handle)
                    Rectangle().fill(Color(nsColor: .windowBackgroundColor).opacity(0.75)).frame(width: max(0, x(start) - handle))
                    Rectangle().fill(Color(nsColor: .windowBackgroundColor).opacity(0.75))
                        .frame(width: max(0, geometry.size.width - x(end) - handle)).offset(x: x(end) + handle)
                    RoundedRectangle(cornerRadius: 9).strokeBorder(.tint, lineWidth: 2.5)
                        .frame(width: max(handle * 2, x(end) - x(start) + handle * 2)).offset(x: x(start) - handle)
                }
                .frame(height: strip)
                .background(.quaternary.opacity(0.5))
                .clipShape(.rect(cornerRadius: 9))
            }
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged {
                onScrub()
                time = t($0.location.x)
            })
            .overlay(alignment: .bottomLeading) {
                grip("Trim start", isLeading: true).offset(x: x(start) - handle).gesture(DragGesture(coordinateSpace: .named("track")).onChanged {
                    trim = (min(t($0.location.x), end - 0.5).clamped(0, duration), end)
                    time = trim!.start
                }.onEnded { _ in commit() })
                grip("Trim end", isLeading: false).offset(x: x(end)).gesture(DragGesture(coordinateSpace: .named("track")).onChanged {
                    trim = (start, max(t($0.location.x), start + 0.5).clamped(0, duration))
                    time = trim!.end
                }.onEnded { _ in commit() })
            }
            .overlay(alignment: .topLeading) {
                Capsule().fill(.white).frame(width: 4, height: strip + 10)
                    .shadow(color: .black.opacity(0.55), radius: 2)
                    .offset(x: x(time) - 2, y: lane - 5).allowsHitTesting(false)
            }
            .coordinateSpace(.named("track"))
        }
        .frame(height: lane + strip)
    }

    @ViewBuilder private func film(track: Double, duration: Double) -> some View {
        if !replay.frames.isEmpty {
            let count = max(1, Int((track / 72).rounded()))
            HStack(spacing: 0) {
                ForEach(0..<count, id: \.self) { index in
                    Color.clear
                        .overlay {
                            FrameImage(replay: replay, offset: (Double(index) + 0.5) / Double(count) * duration, maxPixels: 200)
                                .aspectRatio(contentMode: .fill)
                        }
                        .clipped()
                }
            }
            .allowsHitTesting(false).accessibilityHidden(true)
        }
    }

    private func commit() {
        if let trim { onTrim(trim.start, trim.end) }
        trim = nil
    }

    private func grip(_ label: String, isLeading: Bool) -> some View {
        let radius = 9.0
        return UnevenRoundedRectangle(
            topLeadingRadius: isLeading ? radius : 0, bottomLeadingRadius: isLeading ? radius : 0,
            bottomTrailingRadius: isLeading ? 0 : radius, topTrailingRadius: isLeading ? 0 : radius)
            .fill(.tint)
            .overlay { Capsule().fill(.white.opacity(0.9)).frame(width: 2.5, height: 16) }
            .frame(width: handle, height: strip)
            .contentShape(.rect).pointerStyle(.columnResize)
            .accessibilityLabel(label)
    }
}

private extension Double {
    func clamped(_ low: Double, _ high: Double) -> Double { Swift.min(Swift.max(self, low), high) }
}

/// Sends the replay to the coding agent in use. The arrow offers the others, and copying.
private struct SendButton: View {
    let replay: Replay
    @Environment(AppModel.self) private var model

    var body: some View {
        let targets = model.agents.ordered(for: replay.projectPath)
        let first = model.agents.main(for: replay.projectPath)
        Menu {
            ForEach(targets) { target in
                Button { model.send(replay, to: target) } label: {
                    Label {
                        Text("Send to \(target.menuName)")
                    } icon: {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: target.appURL.path))
                    }
                }
            }
            Divider()
            Button("Copy Message", systemImage: "doc.on.doc") { model.copyForAgent(replay) }
        } label: {
            Label(model.isExporting ? "Exporting…" : first.map { "Send to \($0.name)" } ?? "Copy for Agent",
                  systemImage: first == nil ? "doc.on.doc" : "paperplane.fill")
                .labelStyle(.titleAndIcon)
        } primaryAction: {
            if let first { model.send(replay, to: first) } else { model.copyForAgent(replay) }
        }
        .menuStyle(.button).buttonStyle(.glassProminent)
        .help(first.map { "Send this replay to \($0.menuName)" } ?? "Copy a message for your coding agent")
        .disabled(model.isExporting)
        .onAppear { model.agents.refresh() }
    }
}
