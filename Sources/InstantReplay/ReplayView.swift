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
    private let ticker = Timer.publish(every: 1 / 30, on: .main, in: .common).autoconnect()

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                if replay.frames.isEmpty { noVideo } else {
                    FrameImage(replay: replay, offset: time)
                        .aspectRatio(contentMode: .fit)
                        .clipShape(.rect(cornerRadius: 12))
                        .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
                        .padding(24)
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
                Button { model.copyForAgent(replay) } label: {
                    Label(model.isExporting ? "Exporting…" : "Copy for Agent", systemImage: "sparkles").labelStyle(.titleAndIcon)
                }
                .buttonStyle(.glassProminent)
                .help("Export this replay and copy a prompt that points your coding agent to it")
                .disabled(model.isExporting)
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

    private var timeline: some View {
        let events = replay.events.filter(filter.includes)
        let current = events.last { replay.offset(of: $0) <= time + 0.01 }?.id
        return VStack(spacing: 0) {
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
                List(events, selection: $selected) { event in
                    let isHidden = replay.hidden.contains(event.id)
                    let offset = replay.offset(of: event)
                    EventRow(event: event, time: formatOffset(offset),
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
                .onAppear { if let selected { proxy.scrollTo(selected, anchor: .center) } }
            }
            if let event = replay.events.first(where: { $0.id == selected }), let detail = event.detail {
                Divider()
                ScrollView {
                    Text(detail).font(.callout.monospaced()).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                }
                .frame(height: 170)
            }
        }
    }

    private func toggleHidden(_ id: UUID) {
        model.update(replay.id) { if $0.hidden.remove(id) == nil { $0.hidden.insert(id) } }
    }

    private var controls: some View {
        HStack(spacing: 14) {
            Button {
                if !isPlaying && (time >= replay.trimEnd - 0.05 || time < replay.trimStart) { time = replay.trimStart }
                isPlaying.toggle()
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill").font(.title3).frame(width: 22, height: 22)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain).keyboardShortcut(.space, modifiers: [])
            .accessibilityLabel(isPlaying ? "Pause" : "Play")
            Text(formatOffset(time)).font(.callout.monospacedDigit()).frame(width: 58, alignment: .leading)
            Scrubber(replay: replay, time: $time, onScrub: { isPlaying = false }) { start, end in
                model.update(replay.id) { $0.trimStart = start; $0.trimEnd = end }
            }
            Text(formatOffset(replay.duration)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .padding([.horizontal, .bottom], 16).padding(.top, 8)
    }
}

/// Shows every event as a mark, with a playhead and draggable trim handles.
private struct Scrubber: View {
    let replay: Replay
    @Binding var time: Double
    let onScrub: () -> Void
    let onTrim: (Double, Double) -> Void
    @State private var trim: (start: Double, end: Double)?
    private let handle = 10.0

    var body: some View {
        GeometryReader { geometry in
            let track = max(1, geometry.size.width - handle * 2)
            let duration = max(replay.duration, 0.1)
            let start = trim?.start ?? replay.trimStart, end = trim?.end ?? replay.trimEnd
            let x = { (t: Double) in handle + t / duration * track }
            let t = { (x: Double) in min(max((x - handle) / track * duration, 0), duration) }

            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 8).fill(.quaternary.opacity(0.5))
                Canvas { context, size in
                    for event in replay.events where !replay.hidden.contains(event.id) {
                        let isError = event.level == .error
                        let height = isError ? size.height - 10 : 10
                        let rect = CGRect(x: x(replay.offset(of: event)) - 1, y: (size.height - height) / 2, width: 2, height: height)
                        context.fill(Path(roundedRect: rect, cornerRadius: 1),
                                     with: .color(event.tint.opacity(isError ? 0.9 : 0.6)))
                    }
                }
                Rectangle().fill(.background.opacity(0.6)).frame(width: max(0, x(start) - handle))
                Rectangle().fill(.background.opacity(0.6))
                    .frame(width: max(0, geometry.size.width - x(end) - handle)).offset(x: x(end) + handle)
                RoundedRectangle(cornerRadius: 8).strokeBorder(.tint, lineWidth: 2)
                    .frame(width: max(handle * 2, x(end) - x(start) + handle * 2)).offset(x: x(start) - handle)
                    .allowsHitTesting(false)
                Capsule().fill(.primary).frame(width: 3).offset(x: x(time) - 1.5).allowsHitTesting(false)
            }
            .clipShape(.rect(cornerRadius: 8))
            .contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged {
                onScrub()
                time = t($0.location.x)
            })
            .overlay(alignment: .topLeading) {
                grip("Trim start").offset(x: x(start) - handle).gesture(DragGesture(coordinateSpace: .named("track")).onChanged {
                    trim = (min(t($0.location.x), end - 0.5).clamped(0, duration), end)
                    time = trim!.start
                }.onEnded { _ in commit() })
                grip("Trim end").offset(x: x(end)).gesture(DragGesture(coordinateSpace: .named("track")).onChanged {
                    trim = (start, max(t($0.location.x), start + 0.5).clamped(0, duration))
                    time = trim!.end
                }.onEnded { _ in commit() })
            }
            .coordinateSpace(.named("track"))
        }
        .frame(height: 36)
    }

    private func commit() {
        if let trim { onTrim(trim.start, trim.end) }
        trim = nil
    }

    private func grip(_ label: String) -> some View {
        UnevenRoundedRectangle().fill(.tint)
            .overlay { Capsule().fill(.white.opacity(0.9)).frame(width: 2, height: 14) }
            .frame(width: handle, height: 36)
            .contentShape(.rect).pointerStyle(.columnResize)
            .accessibilityLabel(label)
    }
}

private extension Double {
    func clamped(_ low: Double, _ high: Double) -> Double { Swift.min(Swift.max(self, low), high) }
}
