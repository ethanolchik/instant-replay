import Foundation
import Testing
@testable import ReplayCore

@Test func assemblesLinesAcrossChunksAndStripsANSI() {
    var lines = LineAssembler()
    #expect(lines.append(Data("\u{1B}[32mrea".utf8)) == [])
    #expect(lines.append(Data("dy\u{1B}[0m\r\nnext".utf8)) == ["ready"])
    #expect(lines.flush() == "next")
}

@Test func keepsOnlyTheFinalRedrawOfALine() {
    var lines = LineAssembler()
    #expect(lines.append(Data("10%\r50%\rdone\r\n".utf8)) == ["done"])
}

@Test func findsLocalURLs() {
    #expect(LogReader.localURL(in: "  ➜  Local:   http://localhost:5173/")?.absoluteString == "http://localhost:5173/")
    #expect(LogReader.localURL(in: "Listening on http://0.0.0.0:8000.")?.absoluteString == "http://localhost:8000")
    #expect(LogReader.localURL(in: "see https://example.com/docs") == nil)
}

@Test func classifiesServerLines() {
    #expect(LogReader.level(of: "TypeError: x is undefined") == .error)
    #expect(LogReader.level(of: "warning: old API") == .warning)
    #expect(LogReader.level(of: "compiled with 0 errors") == .info)
}

@Test(arguments: [
    ("Authorization: Bearer abcdef1234567890", "abcdef1234567890"),
    ("postgres://ethan:hunter22@localhost/db", "hunter22"),
    ("DB_PASSWORD=correcthorse", "correcthorse"),
    (#"{"api_key": "abc123xyz"}"#, "abc123xyz"),
    ("GET /cb?token=abc123&x=1", "abc123"),
])
func redactsSecrets(text: String, secret: String) {
    let result = Redactor.redact(text)
    #expect(!result.contains(secret))
    #expect(result.contains("[redacted]"))
}

@Test func leavesOrdinaryTextAlone() {
    let text = "GET /api/orders?page=2 at http://localhost:3000/users"
    #expect(Redactor.redact(text) == text)
}

@Test func trimmingAndHidingControlWhatIsExported() {
    let start = Date(timeIntervalSince1970: 0)
    let events = (0..<5).map {
        ReplayEvent(time: start.addingTimeInterval(Double($0)), kind: .server, title: "\($0)")
    }
    var replay = Replay(title: "t", start: start, end: start.addingTimeInterval(5), command: nil,
                        projectPath: nil, pageURL: nil, events: events)
    replay.trimStart = 1
    replay.trimEnd = 3
    replay.hidden = [events[2].id]
    #expect(replay.exportedEvents.map(\.title) == ["1", "3"])
}

@Test func findsTheFrameShowingAtATime() {
    var replay = Replay(title: "t", start: .now, end: .now, command: nil, projectPath: nil, pageURL: nil, events: [])
    #expect(replay.frame(at: 1) == nil)
    replay.frames = [0, 2, 4].map { FrameRef(offset: $0, file: "\($0)") }
    #expect(replay.frame(at: 0)?.offset == 0)
    #expect(replay.frame(at: 3.9)?.offset == 2)
    #expect(replay.frame(at: 99)?.offset == 4)
}

@Test func namesReplaysAfterTheErrorThenThePage() {
    let log = ReplayEvent(kind: .server, title: "ready")
    let error = ReplayEvent(kind: .console, level: .error, title: "Boom")
    let root = "http://localhost:8080/"
    #expect(replayTitle(events: [error, log], pageTitle: "Home", pageURL: root, project: "shop") == "Boom")
    #expect(replayTitle(events: [log], pageTitle: "Home", pageURL: root, project: "shop") == "Home")
    #expect(replayTitle(events: [], pageTitle: " ", pageURL: root + "cart", project: "shop") == "/cart")
    #expect(replayTitle(events: [], pageTitle: nil, pageURL: root, project: "shop") == "shop")
    #expect(replayTitle(events: [], pageTitle: nil, pageURL: root, project: nil) == "localhost")
    #expect(replayTitle(events: [], pageTitle: nil, pageURL: nil, project: nil) == "Replay")
}
