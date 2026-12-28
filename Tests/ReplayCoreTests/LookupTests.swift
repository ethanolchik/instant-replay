import Foundation
import Testing
@testable import ReplayCore

private func replay(_ project: String?, id: String = UUID().uuidString) -> Replay {
    var replay = Replay(title: "Shop", start: .now, end: .now, command: nil, projectPath: project, pageURL: nil, events: [])
    replay.id = UUID(uuidString: id)!
    return replay
}

@Test func findsReplaysForTheProjectYouAreIn() {
    let shop = replay("/work/shop"), other = replay("/work/shop-admin"), none = replay(nil)
    let all = [other, none, shop]
    #expect(ReplayStore.inProject(all, directory: "/work/shop") == [shop])
    #expect(ReplayStore.inProject(all, directory: "/work/shop/src/cart") == [shop])
    #expect(ReplayStore.inProject(all, directory: "/work") == [other, shop])
    #expect(ReplayStore.inProject(all, directory: "/elsewhere").isEmpty)
}

@Test func findsReplaysByTheStartOfTheirID() {
    let a = replay(nil, id: "AB12CD34-0000-0000-0000-000000000001"), b = replay(nil, id: "AB99CD34-0000-0000-0000-000000000002")
    #expect(ReplayStore.matching([a, b], id: a.shortID) == [a])
    #expect(ReplayStore.matching([a, b], id: "ab").count == 2)
    #expect(ReplayStore.matching([a, b], id: "").isEmpty)
}

@Test func skillIsAddedOnlyForAgentsThatAreThereAndCanBeRemoved() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: home) }
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    #expect(try AgentSkill.install(home: home).count == 1)
    #expect(!FileManager.default.fileExists(atPath: home.appendingPathComponent(".claude").path))
    try FileManager.default.createDirectory(at: home.appendingPathComponent(".claude"), withIntermediateDirectories: true)
    #expect(!AgentSkill.isInstalled(home: home))
    #expect(try AgentSkill.install(home: home).count == 2)
    #expect(AgentSkill.isInstalled(home: home))

    let extra = home.appendingPathComponent(".agents/skills/instant-replay/mine.txt")
    try "keep".write(to: extra, atomically: true, encoding: .utf8)
    try AgentSkill.remove(home: home)
    #expect(!AgentSkill.isInstalled(home: home))
    #expect(FileManager.default.fileExists(atPath: extra.path))
    #expect(!FileManager.default.fileExists(atPath: home.appendingPathComponent(".claude/skills/instant-replay").path))
}
