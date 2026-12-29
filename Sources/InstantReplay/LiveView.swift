import ReplayCore
import SwiftUI

struct LiveView: View {
    @Environment(AppModel.self) private var model
    @Environment(Recorder.self) private var recorder
    @State private var filter = EventFilter.all

    var body: some View {
        @Bindable var recorder = recorder
        Group {
            if recorder.isActive || recorder.canSave || recorder.browserState == .opening {
                HStack(spacing: 0) {
                    preview.frame(minWidth: 300, maxWidth: .infinity, maxHeight: .infinity)
                    Divider()
                    feed.frame(minWidth: 320, maxWidth: 440, maxHeight: .infinity)
                }
            } else {
                WelcomeView()
            }
        }
        .navigationTitle("Live")
        .navigationSubtitle(subtitle)
        .toolbar {
            ToolbarItemGroup {
                Toggle(isOn: $recorder.isPaused) {
                    Label(recorder.isPaused ? "Resume" : "Pause", systemImage: recorder.isPaused ? "play.fill" : "pause.fill")
                }
                .help(recorder.isPaused ? "Resume recording" : "Pause recording")
                Button("Clear", systemImage: "eraser") { recorder.clear() }
                    .help("Discard what's been recorded so far").disabled(!recorder.canSave)
            }
            ToolbarSpacer(.fixed)
            ToolbarItem {
                Button { model.save() } label: {
                    Label("Save Last \(Int(recorder.bufferLength))s", systemImage: "gobackward").labelStyle(.titleAndIcon)
                }
                .buttonStyle(.glassProminent)
                .help("Save what just happened (\(HotKey.label) from any app)")
                .disabled(!recorder.canSave || model.isSaving)
            }
            ToolbarSpacer(.fixed)
            ToolbarItem { MoreMenu() }
        }
    }

    private var subtitle: String {
        if recorder.isPaused { return "Paused" }
        if recorder.stoppedAt != nil { return recorder.browserState == .open ? "Server stopped" : "Not recording" }
        let running = recorder.sessions.filter { $0.exitCode == nil }
        if let session = running.last { return "\(session.name) · \(session.command)" }
        return recorder.isActive ? "Recording" : "Not recording"
    }

    private var preview: some View {
        VStack(spacing: 0) {
            if let frame = recorder.latestFrame {
                Stage(address: displayAddress(recorder.pageURL)) { Image(nsImage: frame).resizable() }
                    .overlay(alignment: .bottom) { RecordingPill().padding(.bottom, 16) }
            } else {
                VStack(spacing: 14) {
                    if recorder.browserState == .opening {
                        ProgressView()
                        Text("Opening the browser…").foregroundStyle(.secondary)
                    } else {
                        Image(systemName: "macwindow").font(.system(size: 44, weight: .light)).foregroundStyle(.secondary)
                        if let url = recorder.detectedURL {
                            Text("Your app is running").font(.title2.weight(.semibold))
                            Text("Only the browser window opened from here is recorded, not your usual one.").foregroundStyle(.secondary)
                            Button("Open \(url.host() ?? "")\(url.port.map { ":\($0)" } ?? "")") { recorder.openBrowser(url) }
                                .buttonStyle(.glassProminent).controlSize(.large)
                        } else {
                            Text(recorder.isActive ? "Recording your server" : "Recording has stopped").font(.title2.weight(.semibold))
                            Text(recorder.isActive ? "Open the page here to record video, clicks and requests too."
                                 : "You can still save what was recorded, or open another page.").foregroundStyle(.secondary)
                            AddressField().frame(maxWidth: 320)
                        }
                    }
                }
                .multilineTextAlignment(.center).padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var feed: some View {
        let events = recorder.events.filter(filter.includes)
        return VStack(spacing: 0) {
            HStack {
                FilterMenu(filter: $filter)
                Spacer()
                Text("\(events.count)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            Divider()
            List(timed(events) { $0.time.formatted(.dateTime.hour().minute().second()) }, id: \.event.id) { item in
                EventRow(event: item.event, time: item.time)
                    .listRowSeparator(.hidden)
                    .help(item.event.detail ?? item.event.title)
            }
            .listStyle(.plain)
            .defaultScrollAnchor(.bottom)
            .overlay {
                if events.isEmpty {
                    ContentUnavailableView("Waiting for Activity", systemImage: "waveform.path", description: Text("Clicks, requests and logs show up here."))
                }
            }
        }
    }
}

/// Shows that recording is on, and how much could be saved right now.
private struct RecordingPill: View {
    @Environment(Recorder.self) private var recorder

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let end = recorder.stoppedAt ?? context.date
            let seconds = Int(end.timeIntervalSince(recorder.recordedSince ?? end).rounded())
            HStack(spacing: 8) {
                Image(systemName: recorder.isPaused ? "pause.fill" : recorder.stoppedAt != nil ? "stop.fill" : "circle.fill")
                    .font(.system(size: 9)).foregroundStyle(recorder.isPaused || !recorder.isActive ? Color.secondary : .red)
                    .symbolEffect(.pulse, isActive: !recorder.isPaused && recorder.isActive)
                Text(recorder.isPaused ? "Paused" : recorder.stoppedAt != nil
                    ? "Server stopped. Last \(max(0, seconds)) seconds kept" : "Last \(max(0, seconds)) seconds").monospacedDigit()
            }
            .font(.callout.weight(.medium))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .glassEffect(.regular, in: .capsule)
        }
    }
}

struct AddressField: View {
    @Environment(Recorder.self) private var recorder
    @State private var text = ""

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "globe").foregroundStyle(.secondary)
            TextField("localhost:3000", text: $text).textFieldStyle(.plain).font(.body.monospaced()).onSubmit(open)
            Button("Open", action: open).disabled(Recorder.url(from: text) == nil)
        }
        .padding(.leading, 14).padding(.trailing, 8).frame(height: 44)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
    }

    private func open() {
        if let url = Recorder.url(from: text) { recorder.openBrowser(url) }
    }
}

struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    private let example = "replay run npm run dev"

    var body: some View {
        VStack(spacing: 32) {
            VStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
                    .shadow(color: .black.opacity(0.25), radius: 14, y: 8).accessibilityHidden(true)
                Text("Catch the bug you just saw").font(.system(size: 30, weight: .bold))
                Text("Instant Replay remembers the last minute of your app.\nWhen something breaks, press **\(HotKey.label)** to keep it.")
                    .font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Start your dev server with").font(.headline)
                    HStack(spacing: 10) {
                        Image(systemName: "terminal").foregroundStyle(.secondary)
                        Text(example).font(.body.monospaced()).textSelection(.enabled)
                        Spacer()
                        Button("Copy") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(example, forType: .string)
                            model.show("Copied")
                        }
                    }
                    .padding(.leading, 14).padding(.trailing, 8).frame(height: 44)
                    .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
                    if !model.isCommandInstalled {
                        HStack {
                            Text("The replay command isn't installed yet.").foregroundStyle(.secondary)
                            Button("Install Command") { model.installCommand() }.buttonStyle(.link)
                        }
                        .font(.callout)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Or record a page that's already running").font(.headline)
                    AddressField()
                }
            }
        }
        // A flexible width lets the text wrap to almost nothing, making the window's content far too tall.
        .frame(width: 460)
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
