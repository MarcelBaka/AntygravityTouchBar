import XCTest
@testable import AgyBarCore

final class SessionGroupingTests: XCTestCase {
    func testGroupsSubagentsUnderRootAndPrioritizesWaiting() {
        let now = Date(timeIntervalSince1970: 2_000_000_000)

        var root1 = SessionRecord(conversationId: "r1", rootConversationId: "r1", cwd: "/a", now: now.addingTimeInterval(-60))
        root1.phase = .working
        var sub1 = SessionRecord(conversationId: "s1", rootConversationId: "r1", cwd: "/a", now: now.addingTimeInterval(-20))
        sub1.phase = .working
        var sub2 = SessionRecord(conversationId: "s2", rootConversationId: "r1", cwd: "/a", now: now.addingTimeInterval(-10))
        sub2.phase = .waiting
        var subDone = SessionRecord(conversationId: "s3", rootConversationId: "r1", cwd: "/a", now: now.addingTimeInterval(-5))
        subDone.phase = .completed

        var root2 = SessionRecord(conversationId: "r2", rootConversationId: "r2", cwd: "/b", now: now.addingTimeInterval(-30))
        root2.phase = .working

        let groups = SessionAggregator.groups(from: [root1, sub1, sub2, subDone, root2], now: now)
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(groups[0].rootConversationId, "r1")
        XCTAssertEqual(groups[0].activeSubagents, 2)
        XCTAssertEqual(groups[0].effectivePhase, .waiting)

        let picked = SessionAggregator.pickActive(from: groups, pinnedRootId: nil)
        XCTAssertEqual(picked?.rootConversationId, "r1")

        let pinned = SessionAggregator.pickActive(from: groups, pinnedRootId: "r2")
        XCTAssertEqual(pinned?.rootConversationId, "r2")
    }

    func testDecayAndTTL() {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        var done = SessionRecord(conversationId: "d1", cwd: "/a", now: now.addingTimeInterval(-900))
        done.phase = .completed
        done.phaseSince = now.addingTimeInterval(-(SessionAggregator.completedDecay + 1))
        done.updatedAt = now.addingTimeInterval(-100)
        XCTAssertEqual(SessionAggregator.decayedPhase(for: done, now: now), .idle)

        var canceled = SessionRecord(conversationId: "c1", cwd: "/a", now: now.addingTimeInterval(-40))
        canceled.phase = .canceled
        canceled.phaseSince = now.addingTimeInterval(-30)
        canceled.updatedAt = now.addingTimeInterval(-30)
        XCTAssertEqual(SessionAggregator.decayedPhase(for: canceled, now: now), .idle)

        var stale = SessionRecord(conversationId: "old", cwd: "/a", now: now.addingTimeInterval(-30_000))
        stale.updatedAt = now.addingTimeInterval(-(SessionAggregator.staleTTL + 10))
        XCTAssertTrue(SessionAggregator.groups(from: [stale], now: now).isEmpty)
    }
}
