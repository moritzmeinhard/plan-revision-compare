import Foundation
import XCTest
@testable import PlanCore

final class FindingsCSVTests: XCTestCase {
    func testDefaultAndLegacySettingsLeaveCSVOff() throws {
        XCTAssertFalse(ReportOptions().exportFindingsCSV)
        XCTAssertFalse(try JSONDecoder().decode(ReportOptions.self, from: Data("{}".utf8)).exportFindingsCSV)
        XCTAssertFalse(try JSONDecoder().decode(ReportOptions.self,
            from: Data(#"{"exportFindingsCSV":"true"}"#.utf8)).exportFindingsCSV)
        var options = ReportOptions()
        options.exportFindingsCSV = true
        XCTAssertTrue(try JSONDecoder().decode(ReportOptions.self,
            from: JSONEncoder().encode(options)).exportFindingsCSV)
    }

    func testUTF8QuotationFormulaNeutralizationAndExclusivePublication() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: folder) }

        let report = folder.appendingPathComponent("Plan Comparison 2.pdf")
        let collision = folder.appendingPathComponent("Plan Comparison 2 - Findings.csv")
        try Data("Keep this file".utf8).write(to: collision)

        let csv = FindingsCSV()
        csv.append(sheet: "  =1+1", finding: "F01", categories: [.previousOnly, .nextOnly], chronological: false)
        csv.append(sheet: "Blätt, \"A\"\nsecond", finding: "F02", categories: [.changed], chronological: true)
        csv.append(sheet: "\tordinary", finding: "F03", categories: [.nextOnly], chronological: true)

        let outcome = try csv.write(beside: report)
        XCTAssertEqual(outcome.lastPathComponent, "Plan Comparison 2 - Findings 2.csv")
        XCTAssertEqual(try Data(contentsOf: collision), Data("Keep this file".utf8))
        let bytes = try Data(contentsOf: outcome)
        XCTAssertEqual(Array(bytes.prefix(3)), [0xEF, 0xBB, 0xBF])
        let content = String(decoding: bytes.dropFirst(3), as: UTF8.self)
        XCTAssertEqual(content,
            "Sheet,Finding,Change type,Status,Comment\r\n" +
            "\"'  =1+1\",\"F01\",\"File A only; File B only\",\"\",\"\"\r\n" +
            "\"Blätt, \"\"A\"\"\nsecond\",\"F02\",\"Changed\",\"\",\"\"\r\n" +
            "\"'\tordinary\",\"F03\",\"Added\",\"\",\"\"\r\n")
        XCTAssertFalse(try fm.contentsOfDirectory(atPath: folder.path).contains { $0.hasSuffix(".tmp") })
    }
}
