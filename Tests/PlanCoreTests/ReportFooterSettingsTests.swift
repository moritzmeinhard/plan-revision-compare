import Foundation
import PDFKit
import XCTest
@testable import PlanCore

final class ReportFooterSettingsTests: XCTestCase {
    func testBrandingIsOptionalAndMalformedValuesDoNotResetOtherSettings() throws {
        let options = try JSONDecoder().decode(ReportOptions.self, from: Data(
            #"{"overview":false,"companyName":42,"reportFooterText":["old"]}"#.utf8
        ))
        XCTAssertFalse(options.overview)
        XCTAssertTrue(options.reportBrandingLine.isEmpty)
        let legacy = try JSONDecoder().decode(ReportOptions.self, from: Data(#"{"overlay":false}"#.utf8))
        XCTAssertFalse(legacy.overlay)
        XCTAssertTrue(legacy.companyName.isEmpty)
        XCTAssertTrue(legacy.reportFooterText.isEmpty)
    }

    func testSettingsNormalizeAndReportShowsBothFieldsWithoutReplacingPaginationOrLinks() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ReportSettingsStore(directory: directory.appendingPathComponent("settings"))
        let a = directory.appendingPathComponent("Branding REV-1.pdf")
        let b = directory.appendingPathComponent("Branding REV-2.pdf")
        try writePlan(a, [Sheet(7)])
        try writePlan(b, [Sheet(9)])
        let source = try [a, b].map { try Data(contentsOf: $0) }
        let standardURL = try PlanComparison.run(paths: [a.path, b.path], settings: store)
        let standard = try XCTUnwrap(PDFDocument(url: standardURL))
        var branded = ReportOptions()
        branded.companyName = "  Müller  &\n Partner  "
        branded.reportFooterText = " For\t internal review only. "
        try store.saveOptions(branded)
        let saved = try store.loadOptions()
        XCTAssertEqual(saved.companyName, "Müller & Partner")
        XCTAssertEqual(saved.reportFooterText, "For internal review only.")
        let brandedURL = try PlanComparison.run(paths: [a.path, b.path], settings: store)
        let report = try XCTUnwrap(PDFDocument(url: brandedURL))
        XCTAssertEqual(report.pageCount, standard.pageCount)
        XCTAssertGreaterThan(report.pageCount, 1)
        for i in 0..<report.pageCount {
            let page = try XCTUnwrap(report.page(at: i))
            let baseline = try XCTUnwrap(standard.page(at: i))
            let content = try XCTUnwrap(page.string)
            XCTAssertTrue(content.contains(saved.companyName), content)
            XCTAssertTrue(content.contains(saved.reportFooterText), content)
            XCTAssertTrue(content.contains("Page \(i + 1) / \(report.pageCount)"), content)
            XCTAssertFalse(baseline.string?.contains(saved.companyName) ?? true)
            XCTAssertEqual(page.annotations.map(\.bounds), baseline.annotations.map(\.bounds))
        }
        XCTAssertEqual(try [a, b].map { try Data(contentsOf: $0) }, source)
        branded.companyName = String(repeating: "W", count: 100)
        branded.reportFooterText = String(repeating: "W", count: 200)
        try store.saveOptions(branded)
        let limited = try store.loadOptions()
        XCTAssertEqual(limited.companyName.count, ReportOptions.companyNameLimit)
        XCTAssertEqual(limited.reportFooterText.count, ReportOptions.reportFooterTextLimit)
    }
}
