import Foundation
import XCTest
@testable import PlanCore

final class SelectionTests: XCTestCase {
    func testInvalidCount() {
        XCTAssertThrowsError(try PlanSelection(paths: ["/tmp/a.pdf"]))
    }

    func testInvalidExtensionAndDifferentFolders() {
        XCTAssertThrowsError(try PlanSelection(paths: ["/tmp/a.pdf", "/tmp/b.txt"]))
        XCTAssertThrowsError(try PlanSelection(paths: ["/tmp/one/a.pdf", "/tmp/two/b.pdf"]))
    }

    func testChronologyRequiresSharedStemAndExplicitRevision() throws {
        let known = try PlanSelection(paths: ["/tmp/Floor_Plan_REV-10.PDF", "/tmp/Floor_Plan_REV-2.pdf"])
        XCTAssertEqual(known.labels, ["Before", "After"])
        XCTAssertEqual(known.a.lastPathComponent, "Floor_Plan_REV-2.pdf")
        let unknown = try PlanSelection(paths: ["/tmp/Drawing_2025.pdf", "/tmp/Drawing_2024.pdf"])
        XCTAssertEqual(unknown.labels, ["File A", "File B"])
        let unrelated = try PlanSelection(paths: ["/tmp/A_REV-1.pdf", "/tmp/B_REV-2.pdf"])
        XCTAssertEqual(unrelated.labels, ["File A", "File B"])
    }
}
