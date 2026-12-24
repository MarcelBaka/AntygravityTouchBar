import XCTest
@testable import AgyBarCore

final class LayoutTests: XCTestCase {
    func testLossyDecodingAndNormalization() {
        let json = """
        {
          "widgets": [
            { "id": "a", "kind": "brand", "options": {} },
            { "id": "b", "kind": "brand", "options": {} },
            { "id": "c", "kind": "removed_future_widget", "options": {} },
            { "id": "d", "kind": "divider", "options": {} },
            { "id": "e", "kind": "divider", "options": {} },
            { "id": "f", "kind": "status", "options": { "shimmer": "off" } }
          ]
        }
        """.data(using: .utf8)!

        let decoded = BarLayout.decode(json)
        XCTAssertNotNil(decoded)
        XCTAssertEqual(decoded?.widgets.map(\.kind), [.brand, .divider, .divider, .status])
        XCTAssertEqual(decoded?.widgets.last?.isOn("shimmer"), false)
    }

    func testNoLimitWidgetsInV1() {
        let rawValues = Set(WidgetKind.allCases.map(\.rawValue))
        XCTAssertFalse(rawValues.contains("usage"))
        XCTAssertFalse(rawValues.contains("weekly"))
        XCTAssertFalse(rawValues.contains("context"))
        XCTAssertFalse(rawValues.contains("cost"))
    }

    func testPresetsRoundTrip() {
        for preset in BarLayout.presets {
            let decoded = BarLayout.decode(preset.layout.encoded())
            XCTAssertEqual(decoded, preset.layout, "Preset \(preset.name) failed round-trip")
        }
    }

    func testMatchesComparesKindsAndEffectiveOptions() {
        let base = BarLayout([WidgetConfig(.brand, options: ["topic": "on"]), WidgetConfig(.status)])
        let sameEffective = BarLayout([WidgetConfig(.brand), WidgetConfig(.status, options: ["detail": "on"])])
        let changedOption = BarLayout([WidgetConfig(.brand, options: ["topic": "off"]), WidgetConfig(.status)])
        XCTAssertTrue(base.matches(sameEffective))
        XCTAssertFalse(base.matches(changedOption))
    }
}
