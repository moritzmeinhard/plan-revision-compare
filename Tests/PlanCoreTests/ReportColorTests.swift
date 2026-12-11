import PlanEngine
import XCTest
@testable import PlanCore

final class ReportColorTests: XCTestCase {
    func testInterleavedReplacementHasYellowAndSeparateEditsKeepDirection() {
        var mask = Mask()
        mask.stroke(1, x: 16, y: 14, 13, 12, 12, 12, 13, 14, 15)
        mask.stroke(2, x: 18, y: 15, 15, 15, 15, 15, 14, 13, 12)
        mask.stroke(1, x: 42, y: 14, 14, 14, 14)
        mask.stroke(2, x: 45, y: 16, 16, 16, 16)
        let ink = mask.marking()
        XCTAssertEqual(ink[mask.index(16, 14)], .changed)
        XCTAssertEqual(ink[mask.index(18, 15)], .changed)
        XCTAssertEqual(ink[mask.index(42, 14)], .previousOnly)
        XCTAssertEqual(ink[mask.index(45, 16)], .nextOnly)
        XCTAssertEqual(ink[mask.index(0, 0)], .shared)
    }

    func testCompetingNearbyContoursRemainDirectional() {
        var mask = Mask()
        mask.stroke(1, x: 16, y: 14, 13, 12, 12, 12, 13, 14, 15)
        mask.stroke(2, x: 18, y: 15, 15, 15, 15, 15, 14, 13, 12)
        mask.stroke(2, x: 13, y: 15, 14, 13, 12, 11, 11, 10)
        let ink = mask.marking()
        XCTAssertFalse(ink.contains(.changed))
        XCTAssertTrue(ink.contains(.previousOnly))
        XCTAssertTrue(ink.contains(.nextOnly))
    }

    func testScanKeepsRawDirectionsAndPaletteUsesExactBytes() {
        var mask = Mask()
        mask.stroke(1, x: 16, y: 14, 13, 12, 12, 12, 13, 14, 15)
        mask.stroke(2, x: 18, y: 15, 15, 15, 15, 15, 14, 13, 12)
        let ink = mask.marking(scan: true)
        XCTAssertFalse(ink.contains(.changed))
        XCTAssertEqual(ink[mask.index(16, 14)], .previousOnly)
        XCTAssertEqual(ink[mask.index(18, 15)], .nextOnly)
        XCTAssertEqual(ReportInk.nextOnly.rgb, [0x2E, 0xB4, 0x01])
        XCTAssertEqual(ReportInk.previousOnly.rgb, [0xEF, 0x24, 0x00])
        XCTAssertEqual(ReportInk.changed.rgb, [0xFF, 0xD9, 0x00])
    }

    private struct Mask {
        let w = 64
        let h = 32
        var pixels = [UInt8](repeating: 0, count: 64 * 32)

        func index(_ x: Int, _ y: Int) -> Int { y * w + x }

        mutating func stroke(_ category: UInt8, x: Int, y: Int...) {
            for (dx, row) in y.enumerated() {
                let i = index(x + dx, row)
                pixels[i] = pixels[i] == 0 ? category : 0
            }
        }

        func marking(scan: Bool = false) -> [ReportInk] {
            ReportMarking.classify(pixels, width: w, height: h, allowReplacement: !scan)
        }
    }
}
