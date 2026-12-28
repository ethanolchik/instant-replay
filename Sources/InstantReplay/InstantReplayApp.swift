import SwiftUI

/// A bare window that keeps the recorder running. The real interface comes next.
@main
struct InstantReplayApp: App {
    @State private var recorder = Recorder()

    var body: some Scene {
        Window("Instant Replay", id: "main") {
            Text("\(recorder.events.count) events").padding(40).onAppear { recorder.start() }
        }
    }
}
