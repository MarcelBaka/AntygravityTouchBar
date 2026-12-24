import XCTest
@testable import AgyBarCore

final class TranscriptReaderTests: XCTestCase {
    func testReadsCompactAndSpacedJSONAndPrunes() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("agytb-tr-\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let line1 = "{\"type\":\"PLANNER_RESPONSE\",\"input_tokens\":100,\"output_tokens\":20}\n"
        try line1.write(to: tmp, atomically: true, encoding: .utf8)

        let reader = TranscriptReader()
        let first = reader.tokens(path: tmp.path)
        XCTAssertEqual(first, TokenSnapshot(inputTokens: 100, outputTokens: 20, cacheReadTokens: 0))

        // Append pretty/spaced JSON line
        let line2 = "{ \"type\": \"PLANNER_RESPONSE\", \"input_tokens\": 250, \"output_tokens\": 40, \"cache_read_tokens\": 90 }\n"
        let h = try FileHandle(forWritingTo: tmp)
        h.seekToEndOfFile()
        h.write(Data(line2.utf8))
        try h.close()

        let second = reader.tokens(path: tmp.path)
        XCTAssertEqual(second, TokenSnapshot(inputTokens: 250, outputTokens: 40, cacheReadTokens: 90))

        // Reject traversal path
        XCTAssertTrue(reader.tokens(path: "/tmp/../etc/passwd") == nil)

        // Truncate/rewrite resets cache cleanly
        let line3 = "{\"type\":\"PLANNER_RESPONSE\",\"input_tokens\":12,\"output_tokens\":3}\n"
        try line3.write(to: tmp, atomically: true, encoding: .utf8)
        let third = reader.tokens(path: tmp.path)
        XCTAssertEqual(third, TokenSnapshot(inputTokens: 12, outputTokens: 3, cacheReadTokens: 0))

        // Prune removes stale entries without crashing
        reader.prune(keeping: [])
        XCTAssertEqual(reader.tokens(path: tmp.path), TokenSnapshot(inputTokens: 12, outputTokens: 3, cacheReadTokens: 0))
    }
}
