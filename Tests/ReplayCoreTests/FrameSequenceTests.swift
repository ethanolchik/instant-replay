import Testing
@testable import ReplayCore

@Test func sequenceKeepsTheFramesAroundAQuickJump() {
    // 100 frames with small steady movement, and something that jumps there and back within two frames.
    var changes = Array(repeating: 5, count: 100)
    changes[0] = 0
    changes[60] = 900
    changes[61] = 900
    let picked = FrameSequence.pick(changes: changes, times: changes.indices.map { Double($0) * 0.08 })
    #expect(picked.count == FrameSequence.maxFrames)
    #expect(Set(picked).isSuperset(of: [0, 59, 60, 61, 99]))
    #expect(picked == picked.sorted())
}

@Test func sequenceKeepsEverythingWhenThereAreFewFrames() {
    #expect(FrameSequence.pick(changes: [0, 3, 0], times: [0, 1, 2]) == [0, 1, 2])
}

@Test func sequenceSkipsScrollingOnTheWayToTheProblem() {
    let scroll = FrameSequence.thumbnailWidth * FrameSequence.thumbnailHeight / 2
    let changes = [0, scroll, scroll, 10, 10, 10, scroll]
    let times = [0.0, 1, 2, 3, 4, 5, 6]
    #expect(FrameSequence.firstSettled(changes: changes, times: times, anchor: 5) == 3)
    // A big change just before the anchor may be the problem itself.
    #expect(FrameSequence.firstSettled(changes: changes, times: times, anchor: 3) == 1)
}
