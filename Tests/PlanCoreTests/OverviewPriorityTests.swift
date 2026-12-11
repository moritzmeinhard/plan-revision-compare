import Foundation
import PDFKit
import XCTest
@testable import PlanCore

final class OverviewPriorityTests: XCTestCase {
    func testReviewOrderKeepsOriginalIndicesAndIsStableWithinEachGroup() {
        let priorities: [OverviewPriority] = [.noVisibleDifferences, .changed, .limitedCoverage,
                                               .changed, .notCompared, .noVisibleDifferences, .limitedCoverage]
        XCTAssertEqual(OverviewPriority.rowOrder(priorities), [4, 2, 6, 1, 3, 0, 5])
        XCTAssertEqual(OverviewPriority.summary(priorities), "3 to check · 2 changed · 2 no visible differences")
    }

    func testOverviewMovesUnalignedThenChangedRowsAheadOfUnchangedWithoutMovingTheirReportPages() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let a = directory.appendingPathComponent("Overview REV-1.pdf")
        let b = directory.appendingPathComponent("Overview REV-2.pdf")
        try writePlan(a, [Sheet(7, label: "A-100"), Sheet(7, label: "A-200"), Sheet(7, label: "A-300")])
        try writePlan(b, [Sheet(7, label: "A-100"), Sheet(9, label: "A-200"), Sheet(9, label: "A-300", design: 3)])
        let url = try PlanComparison.run(paths: [a.path, b.path], options: ReportOptions())
        let document = try XCTUnwrap(PDFDocument(url: url))
        let page = try XCTUnwrap(document.page(at: 0))
        let title = try XCTUnwrap(page.string)
        XCTAssertTrue(title.contains("1 to check · 1 changed · 1 no visible differences"), title)
        XCTAssertTrue(title.contains("Alignment uncertain"), title)
        XCTAssertTrue(title.contains("Not compared"), title)
        let check = try XCTUnwrap(title.range(of: "A-300"))
        let changed = try XCTUnwrap(title.range(of: "A-200"))
        let unchanged = try XCTUnwrap(title.range(of: "A-100"))
        XCTAssertLessThan(check.lowerBound, changed.lowerBound)
        XCTAssertLessThan(changed.lowerBound, unchanged.lowerBound)
        let linkedSheets = page.annotations.filter { $0.type == "Link" }.compactMap { annotation in
            (annotation.destination?.page ?? (annotation.action as? PDFActionGoTo)?.destination.page)?.string
        }
        XCTAssertEqual(linkedSheets.count, 3)
        if linkedSheets.count == 3 {
            XCTAssertTrue(linkedSheets[0].contains("A-300"))
            XCTAssertTrue(linkedSheets[1].contains("A-200"))
            XCTAssertTrue(linkedSheets[2].contains("A-100"))
        }
    }
}
