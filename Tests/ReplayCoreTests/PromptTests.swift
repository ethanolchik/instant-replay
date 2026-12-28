import Foundation
import Testing
@testable import ReplayCore

private let start = Date(timeIntervalSince1970: 1_000)
private let folder = URL(fileURLWithPath: "/nowhere")

private func event(_ offset: Double, _ kind: EventKind, _ title: String, level: EventLevel = .info,
                   detail: String? = nil, status: Int? = nil) -> ReplayEvent {
    ReplayEvent(time: start.addingTimeInterval(offset), kind: kind, level: level, title: title, detail: detail, status: status)
}

private func replay(_ events: [ReplayEvent], note: String? = nil) -> Replay {
    var replay = Replay(title: "Test", start: start, end: start.addingTimeInterval(20), command: nil, projectPath: nil,
                        pageURL: "http://localhost:3000/", events: events)
    replay.note = note
    return replay
}

@Test func promptLeadsWithWhatThePersonSaw() {
    let prompt = Exporter.prompt(for: replay([
        event(1, .action, "Click “Time”", detail: "div.orbit > input.time"),
        event(2, .console, "Unrelated", level: .error),
    ], note: " The slider jumps back "), in: folder)
    #expect(prompt.hasPrefix("Fix this bug in my web app: The slider jumps back\n"))
    #expect(prompt.contains("element: `div.orbit > input.time`"))
    #expect(prompt.contains("may or may not be related"))
    #expect(prompt.contains("Fix only this problem"))
    #expect(!prompt.contains("ask me before"))
}

@Test func promptNamesTheFirstErrorAfterTheLastAction() {
    let prompt = Exporter.prompt(for: replay([
        event(1, .console, "Old noise", level: .error),
        event(5, .action, "Click “Place order”"),
        event(6, .request, "POST /api/checkout", level: .error, status: 500),
        event(7, .console, "Uncaught TypeError", level: .error),
    ]), in: folder)
    #expect(prompt.hasPrefix("Fix this error in my web app: POST /api/checkout -> 500\n"))
    #expect(prompt.contains("- 00:07.0 console: Uncaught TypeError"))
}

@Test func promptAsksWhenNothingSaysWhatIsWrong() {
    let prompt = Exporter.prompt(for: replay([event(1, .action, "Click “Time”")]), in: folder)
    #expect(prompt.contains("No errors were recorded"))
    #expect(prompt.contains("ask me before changing anything"))
}
