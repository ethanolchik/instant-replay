import Foundation

public enum ReplayStore {
    public static func folder(for id: UUID) -> URL {
        Paths.replays.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    /// Writes a new replay and its frames. Frame times are clamped to the replay's range.
    public static func create(_ replay: Replay, frames: [Frame]) throws -> Replay {
        var replay = replay
        let folder = folder(for: replay.id)
        try FileManager.default.createDirectory(
            at: folder.appendingPathComponent("frames"), withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700])
        for (index, frame) in frames.enumerated() {
            let file = String(format: "frames/%05d.jpg", index)
            try frame.data.write(to: folder.appendingPathComponent(file))
            replay.frames.append(FrameRef(offset: max(0, frame.time.timeIntervalSince(replay.start)), file: file))
        }
        try save(replay)
        return replay
    }

    public static func save(_ replay: Replay) throws {
        try JSONEncoder().encode(replay)
            .write(to: folder(for: replay.id).appendingPathComponent("replay.json"), options: .atomic)
    }

    public static func loadAll() -> [Replay] {
        let folders = (try? FileManager.default.contentsOfDirectory(at: Paths.replays, includingPropertiesForKeys: nil)) ?? []
        return folders.compactMap {
            guard let data = try? Data(contentsOf: $0.appendingPathComponent("replay.json")) else { return nil }
            return try? JSONDecoder().decode(Replay.self, from: data)
        }.sorted { $0.end > $1.end }
    }
}
