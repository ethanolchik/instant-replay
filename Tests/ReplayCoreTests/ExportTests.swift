import AppKit
import AVFoundation
import Testing
@testable import ReplayCore

private func jpeg(width: Int, height: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    return rep.representation(using: .jpeg, properties: [:])!
}

@Test func exportsATrimmedReplayIntoItsProject() async throws {
    let temp = FileManager.default.temporaryDirectory.appendingPathComponent("replay-test-\(UUID().uuidString)")
    setenv("INSTANT_REPLAY_HOME", temp.appendingPathComponent("home").path, 1)
    defer { try? FileManager.default.removeItem(at: temp) }
    try Paths.prepare()
    let project = temp.appendingPathComponent("project")
    try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
    _ = Git.run(["init"], in: project.path)

    let start = Date(timeIntervalSince1970: 1_000)
    let events = [
        ReplayEvent(time: start.addingTimeInterval(0.5), kind: .server, title: "before the trim"),
        ReplayEvent(time: start.addingTimeInterval(2), kind: .console, level: .error, title: "Boom", detail: "at line 4"),
    ]
    var replay = Replay(title: "Boom", start: start, end: start.addingTimeInterval(4), command: "npm run dev",
                        projectPath: project.path, pageURL: nil, events: events)
    // Odd and changing sizes happen when the browser window is resized while recording.
    replay = try ReplayStore.create(replay, frames: [
        Frame(time: start.addingTimeInterval(-3), data: jpeg(width: 321, height: 201)),
        Frame(time: start.addingTimeInterval(1.5), data: jpeg(width: 200, height: 300)),
    ])
    #expect(replay.frames.map(\.offset) == [0, 1.5])
    replay.trimStart = 1
    replay.trimEnd = 3.5

    let folder = try await Exporter.export(replay, options: ExportOptions())
    let readme = try String(contentsOf: folder.appendingPathComponent("README.md"), encoding: .utf8)
    #expect(readme.contains("00:01.0  console     ERROR Boom"))
    #expect(readme.contains("at line 4"))
    #expect(!readme.contains("before the trim"))
    let json = try String(contentsOf: folder.appendingPathComponent("events.json"), encoding: .utf8)
    #expect(json.contains(#""time" : "00:01.0""#))
    #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("sequence.jpg").path))
    let prompt = Exporter.prompt(for: replay, in: folder)
    #expect(prompt.contains("sequence.jpg"))
    #expect(prompt.contains("video.mp4"))
    let duration = try await AVURLAsset(url: folder.appendingPathComponent("video.mp4")).load(.duration).seconds
    #expect(abs(duration - 2.5) < 0.2)
    #expect(Git.run(["status", "--porcelain"], in: project.path) == "")
}
