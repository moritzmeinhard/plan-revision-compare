import Foundation
import PDFKit
import XCTest
@testable import PlanCore

final class ReportViewTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    func testEachViewCanRenderByItself() throws {
        let pair = try plans([Sheet(7), Sheet(7, label: "QA-20")], [Sheet(9)])
        for (index, key) in views.enumerated() {
            var options = empty()
            options[keyPath: key] = true
            let pdf = try export(pair, options)
            XCTAssertEqual(pdf.pageCount, 1)
            let page = try XCTUnwrap(pdf.page(at: 0))
            let content = try XCTUnwrap(page.string)
            XCTAssertTrue(content.contains(["Overview", "Overlay", "Detail Views", "Differences Only",
                                            "Full Sheets", "Removed"][index]), content)
            XCTAssertTrue(content.contains("Sample REV-1.pdf"), content)
            XCTAssertTrue(content.contains("Sample REV-2.pdf"), content)
            XCTAssertFalse(content.contains("‹ Overview"), content)
            XCTAssertTrue(page.annotations.isEmpty)
        }
    }

    func testNoViewAndNoApplicableViewDoNotCreateAnyFiles() throws {
        let pair = try plans([Sheet(7)], [Sheet(7)])
        let before = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
        XCTAssertThrowsError(try export(pair, empty())) { error in
            XCTAssertTrue(error.localizedDescription.contains("at least one report view"))
        }
        var detail = empty()
        detail.excerpts = true
        XCTAssertThrowsError(try export(pair, detail)) { error in
            XCTAssertTrue(error.localizedDescription.contains("None of the selected views"))
        }
        detail.excerpts = false
        detail.differencesOnly = true
        XCTAssertThrowsError(try export(pair, detail))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted(), before)
    }

    func testOverviewOnlyAndDisabledDetailsNeverLinkToAbsentPages() throws {
        let pair = try plans([Sheet(7), Sheet(7, label: "QA-20")], [Sheet(9)])
        var options = empty()
        options.overview = true
        let single = try export(pair, options)
        XCTAssertEqual(single.pageCount, 1)
        XCTAssertTrue(try XCTUnwrap(single.page(at: 0)).annotations.isEmpty)
        options.overlay = true
        let combined = try export(pair, options)
        let overview = try XCTUnwrap(combined.page(at: 0))
        let overlay = try XCTUnwrap(combined.page(at: 1))
        XCTAssertEqual(overview.annotations.count, 1)
        XCTAssertEqual(overlay.annotations.count, 1)
        XCTAssertTrue(try XCTUnwrap(overview.string).contains("Removed"))
        XCTAssertEqual(destinations(overview), [1])
        XCTAssertEqual(destinations(overlay), [0])
    }

    func testMixedViewsKeepMeaningfulLinksAndInlineExceptions() throws {
        let pair = try plans([Sheet(7), Sheet(7, label: "QA-20"), Sheet(7, label: "QA-30")],
                             [Sheet(9), Sheet(9, label: "QA-30", design: 3)])
        var options = empty()
        options.differencesOnly = true
        options.excerpts = true
        let pdf = try export(pair, options)
        XCTAssertEqual(pdf.pageCount, 2)
        let detail = try XCTUnwrap(pdf.page(at: 0)), differences = try XCTUnwrap(pdf.page(at: 1))
        XCTAssertEqual(destinations(detail), [1, 1])
        XCTAssertEqual(destinations(differences), [0])
        let content = try XCTUnwrap(detail.string)
        XCTAssertTrue(content.contains("Other sheets"))
        XCTAssertTrue(content.contains("with uncertain alignment"), content)
        XCTAssertTrue(content.contains("removed"))
        XCTAssertFalse(content.contains("‹ Overview"))
    }

    func testEachExcerptNumberReturnsToTheMatchingSheetMap() throws {
        let pair = try plans([Sheet(7), Sheet(7, label: "QA-20", design: 1)],
                             [Sheet(9, label: "QA-20", design: 1), Sheet(9)])
        let pdf = try export(pair, ReportOptions(differencesOnly: true, fullSheets: true))
        let pages = try (0..<pdf.pageCount).map { try XCTUnwrap(pdf.page(at: $0)) }
        let excerpts = pages.filter { $0.string?.contains("Detail Views") == true }
        XCTAssertEqual(excerpts.count, 2)
        for excerpt in excerpts {
            let code = try XCTUnwrap(excerpt.string?.contains("F01") == true ? "F01" :
                                      (excerpt.string?.contains("F02") == true ? "F02" : nil))
            let link = try XCTUnwrap(excerpt.annotations.first { a in
                a.type == "Link" && a.bounds.minX < 55 && a.bounds.midY > 250
            })
            let target = try XCTUnwrap(link.destination ?? (link.action as? PDFActionGoTo)?.destination)
            let map = try XCTUnwrap(target.page)
            XCTAssertTrue(map.string?.contains("Overlay") == true)
            XCTAssertTrue(map.string?.contains(code) == true)
            XCTAssertGreaterThan(target.point.y, 0)
            XCTAssertLessThan(target.point.y, 595)
            XCTAssertTrue(destinations(excerpt).contains(0))
        }
    }

    func testExcerptFallsBackToWholeSheetWhenNoMarkedMapWasIncluded() throws {
        let pair = try plans([Sheet(7)], [Sheet(9)])
        var options = empty()
        options.excerpts = true
        options.fullSheets = true
        let pdf = try export(pair, options)
        XCTAssertEqual(pdf.pageCount, 2)
        XCTAssertEqual(destinations(try XCTUnwrap(pdf.page(at: 0))), [1, 1])
    }

    func testUnchangedFilterControlsGraphicPagesOnly() throws {
        let pair = try plans([Sheet(7), Sheet(7, label: "QA-20", design: 1)],
                             [Sheet(7, label: "QA-20", design: 1), Sheet(9)])
        var options = ReportOptions(fullSheets: true)
        options.includeUnchanged = false
        let pdf = try export(pair, options)
        XCTAssertEqual(pdf.pageCount, 4)
        XCTAssertTrue(try XCTUnwrap(pdf.page(at: 0)?.string).contains("No visible differences"))
        options.includeUnchanged = true
        XCTAssertEqual(try export(pair, options).pageCount, 6)
    }

    func testAllViewsComposeMixedReorderedSetWithOnePageNumberForEachPDFPage() throws {
        let pair = try plans([Sheet(7), Sheet(7, label: "QA-20", design: 1), Sheet(7, label: "QA-30")],
                             [Sheet(7, label: "QA-20", design: 1), Sheet(9), Sheet(7, label: "QA-40", design: 2)])
        let pdf = try export(pair, ReportOptions(differencesOnly: true, fullSheets: true))
        XCTAssertEqual(pdf.pageCount, 9)
        for i in 0..<pdf.pageCount {
            let page = try XCTUnwrap(pdf.page(at: i))
            XCTAssertTrue(try XCTUnwrap(page.string).contains("Page \(i + 1) / \(pdf.pageCount)"))
            XCTAssertTrue(destinations(page).allSatisfy { (0..<pdf.pageCount).contains($0) })
        }
        XCTAssertEqual(destinations(try XCTUnwrap(pdf.page(at: 0))), [1, 7, 8, 5])
    }

    func testExcerptsOnlyPreserveNeutralLabelsAndScanEvidence() throws {
        var scan = Sheet(9)
        scan.scan = true
        var options = empty()
        options.excerpts = true
        let pair = [directory.appendingPathComponent("A.pdf"), directory.appendingPathComponent("B.pdf")]
        try writePlan(pair[0], [Sheet(7)])
        try writePlan(pair[1], [scan])
        let pdf = try export(pair, options)
        let page = try XCTUnwrap(pdf.page(at: 0))
        let content = try XCTUnwrap(page.string)
        XCTAssertTrue(content.contains("File A: A.pdf"), content)
        XCTAssertTrue(content.contains("File B: B.pdf"), content)
        XCTAssertTrue(content.contains("Verify scan against original"), content)
        XCTAssertFalse(content.contains("Before"))
        XCTAssertTrue(page.annotations.isEmpty)
    }

    func testExceptionOnlyDoesNotRenderAPlanForAResolvedPair() throws {
        var options = empty()
        options.exceptionSheets = true
        let resolved = try plans([Sheet(7)], [Sheet(9)])
        XCTAssertThrowsError(try export(resolved, options))
        try writePlan(resolved[1], [Sheet(9, design: 3)])
        let pdf = try export(resolved, options)
        XCTAssertEqual(pdf.pageCount, 1)
        XCTAssertTrue(try XCTUnwrap(pdf.page(at: 0)?.string).contains("Alignment uncertain"))
        XCTAssertFalse(try XCTUnwrap(pdf.page(at: 0)?.string).contains("No visible differences"))
    }

    func testLegacyOptionsAndAnExplicitAllOffChoiceRoundTrip() throws {
        let store = ReportSettingsStore(directory: directory)
        try Data(#"{"differencesOnly":true,"fullSheets":false}"#.utf8)
            .write(to: directory.appendingPathComponent("Report.json"))
        let old = try store.loadOptions()
        XCTAssertTrue(old.overview && old.overlay && old.excerpts && old.exceptionSheets && old.includeUnchanged)
        XCTAssertTrue(old.differencesOnly)
        XCTAssertFalse(old.fullSheets)
        let off = empty()
        try store.saveOptions(off)
        XCTAssertEqual(try store.loadOptions(), off)
        XCTAssertFalse(try store.loadOptions().hasViews)
    }

    private var views: [WritableKeyPath<ReportOptions, Bool>] {
        [\.overview, \.overlay, \.excerpts, \.differencesOnly, \.fullSheets, \.exceptionSheets]
    }

    private func empty() -> ReportOptions {
        ReportOptions(overview: false, overlay: false, excerpts: false, exceptionSheets: false)
    }

    private func plans(_ a: [Sheet], _ b: [Sheet]) throws -> [URL] {
        let urls = ["Sample REV-1.pdf", "Sample REV-2.pdf"].map { directory.appendingPathComponent($0) }
        try writePlan(urls[0], a)
        try writePlan(urls[1], b)
        return urls
    }

    private func export(_ pair: [URL], _ options: ReportOptions) throws -> PDFDocument {
        let output = try PlanComparison.run(paths: pair.map(\.path), options: options)
        return try XCTUnwrap(PDFDocument(url: output))
    }

    private func destinations(_ page: PDFPage) -> [Int] {
        page.annotations.filter { $0.type == "Link" }.map { link in
            guard let target = link.destination?.page ?? (link.action as? PDFActionGoTo)?.destination.page,
                  let document = page.document else { return -1 }
            return document.index(for: target)
        }
    }
}
