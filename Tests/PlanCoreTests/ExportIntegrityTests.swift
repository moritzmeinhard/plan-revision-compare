import Foundation
import XCTest
@testable import PlanCore

final class ExportIntegrityTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    func testReplacementEvenWithSameLengthAndTimestampStopsPublication() throws {
        let source = folder.appendingPathComponent("source.pdf")
        try Data("old".utf8).write(to: source)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: source.path)
        let input = try InputCheck(source)
        try input.verify(source)
        XCTAssertThrowsError(try SafeExport.write(in: folder) { output in
            try Data("unpublished".utf8).write(to: output)
            try Data("new".utf8).write(to: source, options: .atomic)
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: source.path)
            try input.verify(source)
        }) { error in
            guard case CompareError.inputChanged = error else { return XCTFail("Unexpected error: \(error)") }
        }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["source.pdf"])
    }

    func testValidationFailureLeavesNoSidecarOrTemporaryFile() throws {
        XCTAssertThrowsError(try OutputPublisher.write(Data("truncated".utf8), in: folder, stem: "copy", ext: "pdf") {
            XCTAssertEqual(try Data(contentsOf: $0), Data("truncated".utf8))
            throw CompareError.report
        })
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    func testExistingSymlinkIsNotFollowedOrOverwritten() throws {
        let source = folder.appendingPathComponent("protected.txt")
        try Data("keep".utf8).write(to: source)
        let link = folder.appendingPathComponent("note.txt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: source)
        let url = try OutputPublisher.write(Data("new".utf8), in: folder, stem: "note", ext: "txt")
        XCTAssertEqual(url.lastPathComponent, "note 2.txt")
        XCTAssertEqual(try Data(contentsOf: source), Data("keep".utf8))
        XCTAssertEqual(try Data(contentsOf: url), Data("new".utf8))
    }

    func testOversizedSettingsFailClosed() throws {
        let file = folder.appendingPathComponent("Report.json")
        try (Data("{}".utf8) + Data(repeating: 32, count: 1_048_577)).write(to: file)
        XCTAssertThrowsError(try ReportSettingsStore(directory: folder).loadOptions())
    }
}
