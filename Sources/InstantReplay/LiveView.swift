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
        let running = recorder.sessions.filter { $0.exitCode == nil }
        if let session = running.last { return "\(session.name) · \(session.command)" }
        return recorder.isActive ? "Recording" : "Not recording"
    }

    private var preview: some View {
        VStack(spacing: 0) {
            if let frame = recorder.latestFrame {
                Image(nsImage: frame).resizable().aspectRatio(contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 12))
                    .shadow(color: .black.opacity(0.18), radius: 16, y: 6)
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                            Text("Recording your server").font(.title2.weight(.semibold))
                            Text("Open the page here to record video, clicks and requests too.").foregroundStyle(.secondary)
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
            List(events) { event in
                EventRow(event: event, time: event.time.formatted(.dateTime.hour().minute().second()))
                    .listRowSeparator(.hidden)
                    .help(event.detail ?? event.title)
            }
            .listStyle(.plain)
            .defaultScrollAnchor(.bottom)
            .overlay {
                if events.isEmpty { Text("Waiting for activity…").foregroundStyle(.secondary) }
            }
        }
    }
}

struct AddressField: View {
    @Environment(Recorder.self) private var recorder
    @State private var text = ""

    var body: some View {
        HStack {
            TextField("localhost:3000", text: $text).textFieldStyle(.roundedBorder).onSubmit(open)
            Button("Open", action: open).disabled(Recorder.url(from: text) == nil)
        }
        .controlSize(.large)
    }

    private func open() {
        if let url = Recorder.url(from: text) { recorder.openBrowser(url) }
    }
}

struct WelcomeView: View {
    @Environment(AppModel.self) private var model
    private let example = "replay run npm run dev"

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Catch the bug you just saw").font(.largeTitle.weight(.bold))
                Text("Instant Replay remembers the last minute of your app. When something breaks, press \(HotKey.label) to keep it.")
                    .font(.title3).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Start your dev server with").font(.headline)
                HStack {
                    Text(example).font(.title3.monospaced()).textSelection(.enabled)
                    Spacer()
                    Button("Copy", systemImage: "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(example, forType: .string)
                        model.show("Copied")
                    }
                    .labelStyle(.iconOnly).buttonStyle(.borderless)
                }
                .padding(14)
                .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 12))
                if !model.isCommandInstalled {
                    HStack {
                        Text("The replay command isn't installed yet.").foregroundStyle(.secondary)
                        Button("Install Command") { model.installCommand() }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Or record a page that's already running").font(.headline)
                AddressField()
            }
        }
        // A flexible width lets the text wrap to almost nothing, making the window's content far too tall.
        .frame(width: 520)
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
