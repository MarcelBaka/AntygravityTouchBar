import XCTest
@testable import AgyBarCore

final class StoreTests: XCTestCase {
    func testAtomicWriteAndReadSessionRecord() {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("agytb-store-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        setenv("AGYTB_HOME", tmp.path, 1)
        defer { unsetenv("AGYTB_HOME") }

        var rec = SessionRecord(conversationId: "abc/def", cwd: "/tmp/proj", now: Date(timeIntervalSince1970: 1_700_000_000))
        rec.phase = .working
        rec.activity = .editing
        rec.detail = "Theme.swift"

        let url = Store.sessionFile(rec.conversationId)
        Store.write(rec, to: url)
        let loaded = Store.read(SessionRecord.self, from: url)
        XCTAssertEqual(loaded, rec)

        Store.clearSessions()
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }
}
