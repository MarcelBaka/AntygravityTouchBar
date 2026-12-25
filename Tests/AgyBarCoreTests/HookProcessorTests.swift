import XCTest
@testable import AgyBarCore

final class HookProcessorTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

    func testSessionStartAndPreInvocation() {
        let s1 = HookProcessor.apply([
            "hookEventName": "SessionStart",
            "conversationId": "conv-1",
            "cwd": "/tmp/demo",
            "modelName": "gemini-helium-xhigh",
        ], to: nil, now: t0)
        XCTAssertEqual(s1?.phase, .idle)
        XCTAssertEqual(s1?.cwd, "/tmp/demo")
        XCTAssertEqual(s1?.modelName, "gemini-helium-xhigh")

        let s2 = HookProcessor.apply([
            "hookEventName": "PreInvocation",
            "conversationId": "conv-1",
            "invocationNum": 0,
            "lastUserInput": "Fix the failing unit test suite",
        ], to: s1, now: t0.addingTimeInterval(2))
        XCTAssertEqual(s2?.phase, .working)
        XCTAssertEqual(s2?.activity, .thinking)
        XCTAssertEqual(s2?.topic, "Fix the failing unit")
        XCTAssertEqual(s2?.turnStartedAt, t0.addingTimeInterval(2))
        XCTAssertEqual(s2?.toolCount, 0)
    }

    func testPreAndPostToolUseClassification() {
        let base = SessionRecord(conversationId: "c1", cwd: "/repo", now: t0)
        let pre = HookProcessor.apply([
            "hookEventName": "PreToolUse",
            "conversationId": "c1",
            "toolCall": [
                "id": "t1",
                "name": "edit_file",
                "args": ["Path": "/repo/Sources/BarView.swift"],
            ] as [String: Any],
        ], to: base, now: t0.addingTimeInterval(1))
        XCTAssertEqual(pre?.phase, .working)
        XCTAssertEqual(pre?.activity, .editing)
        XCTAssertEqual(pre?.detail, "BarView.swift")
        XCTAssertEqual(pre?.toolCount, 1)

        let postErr = HookProcessor.apply([
            "hookEventName": "PostToolUse",
            "conversationId": "c1",
            "toolCall": ["id": "t1", "name": "edit_file"],
            "error": "conflict",
        ], to: pre, now: t0.addingTimeInterval(2))
        XCTAssertEqual(postErr?.phase, .working)
        XCTAssertEqual(postErr?.activity, .checkingResults)
        XCTAssertTrue(postErr?.inFlight.isEmpty ?? false)
    }

    func testAskQuestionSetsWaitingState() {
        let r1 = HookProcessor.apply([
            "hookEventName": "PreToolUse",
            "conversationId": "c1",
            "toolCall": [
                "id": "ask1",
                "name": "ask_question",
                "args": [
                    "questions": [
                        ["question": "Which option?", "options": ["A", "B"]] as [String: Any],
                    ],
                ],
            ] as [String: Any],
        ], to: nil, now: t0)
        XCTAssertEqual(r1?.phase, .waiting)
        XCTAssertEqual(r1?.message, "2 options · ask_question")

        let r2 = HookProcessor.apply([
            "hookEventName": "PostToolUse",
            "conversationId": "c1",
            "toolCall": ["id": "ask1", "name": "ask_question"],
        ], to: r1, now: t0.addingTimeInterval(10))
        XCTAssertEqual(r2?.phase, .working)
        XCTAssertEqual(r2?.activity, .thinking)
    }

    func testStopReasonsAndFullyIdle() {
        var working = SessionRecord(conversationId: "c1", cwd: "/repo", now: t0)
        working.phase = .working
        working.turnStartedAt = t0

        let bg = HookProcessor.apply([
            "hookEventName": "Stop",
            "conversationId": "c1",
            "terminationReason": "NO_TOOL_CALL",
            "fullyIdle": false,
        ], to: working, now: t0.addingTimeInterval(30))
        XCTAssertEqual(bg?.phase, .working)
        XCTAssertEqual(bg?.activity, .backgroundTask)

        let done = HookProcessor.apply([
            "hookEventName": "Stop",
            "conversationId": "c1",
            "terminationReason": "NO_TOOL_CALL",
            "fullyIdle": true,
        ], to: working, now: t0.addingTimeInterval(84))
        XCTAssertEqual(done?.phase, .completed)
        XCTAssertEqual(done?.lastTurnDuration, 84)

        let canceled = HookProcessor.apply([
            "hookEventName": "Stop",
            "conversationId": "c1",
            "terminationReason": "USER_CANCELED",
            "fullyIdle": true,
        ], to: working, now: t0.addingTimeInterval(5))
        XCTAssertEqual(canceled?.phase, .canceled)

        let errored = HookProcessor.apply([
            "hookEventName": "Stop",
            "conversationId": "c1",
            "terminationReason": "MAX_INVOCATIONS",
            "fullyIdle": true,
        ], to: working, now: t0.addingTimeInterval(12))
        XCTAssertEqual(errored?.phase, .error)
        XCTAssertEqual(errored?.message, "Max invocations")
    }

    func testRunCommandClassification() {
        XCTAssertEqual(HookProcessor.classifyCommand("swift test --filter Foo"), .runningTests)
        XCTAssertEqual(HookProcessor.classifyCommand("swift build -c release"), .building)
        XCTAssertEqual(HookProcessor.classifyCommand("git status --short"), .reviewing)
        XCTAssertEqual(HookProcessor.classifyCommand("rg BarView Sources/"), .searching)
        XCTAssertEqual(HookProcessor.classifyCommand("ls -la"), .runningCommands)
    }

    func testSearchToolClassification() {
        let (act, detail) = HookProcessor.classify(tool: "grep_search", args: ["query": "TouchBar"])
        XCTAssertEqual(act, .searching)
        XCTAssertEqual(detail, "TouchBar")
    }

    func testIgnoresInternalScratchCwd() {
        let s1 = HookProcessor.apply([
            "hookEventName": "PreToolUse",
            "conversationId": "c-scratch",
            "cwd": "/Users/alice/.gemini/antigravity/brain/1234/scratch",
            "toolCall": ["id": "t1", "name": "read_file", "args": ["Path": "/tmp/a.txt"]] as [String: Any],
        ], to: nil, now: t0)
        XCTAssertEqual(s1?.cwd, "")

        let s2 = HookProcessor.apply([
            "hookEventName": "PreToolUse",
            "conversationId": "c-ws",
            "cwd": "/Users/alice/.gemini/antigravity/brain/1234/scratch",
            "workspacePaths": ["/Users/alice/Projects/MyApp"],
            "toolCall": ["id": "t2", "name": "read_file", "args": ["Path": "/tmp/a.txt"]] as [String: Any],
        ], to: nil, now: t0)
        XCTAssertEqual(s2?.cwd, "/Users/alice/Projects/MyApp")
    }

    func testOutputJSONNeverBlocks() {
        XCTAssertEqual(HookProcessor.outputJSON(forHookEvent: "PreToolUse"), "{}")
        XCTAssertEqual(HookProcessor.outputJSON(forHookEvent: "Stop"), "{\"decision\":\"allow\"}")
    }
}
