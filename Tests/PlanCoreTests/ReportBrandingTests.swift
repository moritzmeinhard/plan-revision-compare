import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import XCTest
@testable import PlanCore

final class ReportBrandingTests: XCTestCase {
    private var directory: URL!
    private var store: ReportSettingsStore!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        store = ReportSettingsStore(directory: directory.appendingPathComponent("settings"))
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    func testExistingSettingsMigrateAndResetIndependentlyOfLogo() throws {
        try FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        let oldData = Data(#"{"differencesOnly":true,"fullSheets":false}"#.utf8)
        try oldData.write(to: store.directory.appendingPathComponent("Report.json"))
        XCTAssertEqual(try store.loadOptions(), .init(differencesOnly: true))
        XCTAssertNil(store.loadLogo())
        let source = try logo(.png, width: 360, height: 120)
        _ = try store.importLogo(from: source)
        XCTAssertEqual(try Data(contentsOf: store.directory.appendingPathComponent("Report.json")), oldData)
        try store.saveOptions(.init())
        XCTAssertEqual(try store.loadOptions(), .init())
        XCTAssertNotNil(store.loadLogo())
        try store.removeLogo()
        try store.removeLogo()
        XCTAssertNil(store.loadLogo())
    }

    func testPNGNormalizationAndJPEGReplacement() throws {
        let png = try logo(.png, width: 3_000, height: 1_000)
        let normalized = try store.importLogo(from: png)
        XCTAssertEqual(normalized.width, 960)
        XCTAssertEqual(normalized.height, 320)
        XCTAssertNotEqual(normalized.alphaInfo, .none)
        try FileManager.default.removeItem(at: png)
        XCTAssertEqual(store.loadLogo()?.height, 320)
        let jpeg = try logo(.jpeg, width: 180, height: 360)
        _ = try store.importLogo(from: jpeg)
        XCTAssertEqual(store.loadLogo()?.width, 180)
        XCTAssertEqual(store.loadLogo()?.height, 360)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: store.directory.path), ["Report Logo.png"])
    }

    func testRejectsInvalidOrOversizedImageWithoutLosingExistingLogo() throws {
        _ = try store.importLogo(from: logo(.png, width: 120, height: 80))
        let invalid = directory.appendingPathComponent("malformed.png")
        try Data("invalid".utf8).write(to: invalid)
        XCTAssertThrowsError(try store.importLogo(from: invalid))
        XCTAssertThrowsError(try store.importLogo(from: logo(.gif, width: 120, height: 80)))
        XCTAssertThrowsError(try store.importLogo(from: logo(.png, width: 16_400, height: 16)))
        XCTAssertEqual(store.loadLogo()?.width, 120)
    }

    func testAllReportPagesRenderLogoAndBrokenOrRemovedLogoKeepsExportUsable() throws {
        let a = directory.appendingPathComponent("Fixture REV-A.pdf")
        let b = directory.appendingPathComponent("Fixture REV-B.pdf")
        try writePlan(a, [Sheet(7), Sheet(7, label: "A-20")])
        try writePlan(b, [Sheet(9), Sheet(7, label: "A-40")])
        let options = ReportOptions(differencesOnly: true, fullSheets: true)
        try store.saveOptions(options)
        let plain = try export(a, b)
        _ = try store.importLogo(from: logo(.png, width: 360, height: 120))
        let branded = try export(a, b)
        XCTAssertEqual(branded.pageCount, 7)
        XCTAssertEqual(plain.pageCount, branded.pageCount)
        for index in 0..<branded.pageCount {
            let page = try XCTUnwrap(branded.page(at: index))
            let unbranded = try XCTUnwrap(plain.page(at: index))
            let mark = try XCTUnwrap(coloredMark(page))
            XCTAssertEqual(mark.width / mark.height, 3, accuracy: 0.18)
            XCTAssertGreaterThan(mark.width, 45)
            XCTAssertLessThanOrEqual(mark.maxX, 818)
            XCTAssertNil(try coloredMark(unbranded))
            XCTAssertEqual(page.string, unbranded.string)
            XCTAssertEqual(page.annotations.map(\.bounds), unbranded.annotations.map(\.bounds))
        }
        try Data("broken".utf8).write(to: store.directory.appendingPathComponent("Report Logo.png"))
        XCTAssertNil(try coloredMark(XCTUnwrap(try export(a, b).page(at: 0))))
        try store.removeLogo()
        XCTAssertNil(try coloredMark(XCTUnwrap(try export(a, b).page(at: 0))))
    }

    private func export(_ a: URL, _ b: URL) throws -> PDFDocument {
        let url = try PlanComparison.run(paths: [a.path, b.path], settings: store)
        return try XCTUnwrap(PDFDocument(url: url))
    }

    private func coloredMark(_ page: PDFPage) throws -> CGRect? {
        let bounds = page.bounds(for: .mediaBox)
        let canvas = try XCTUnwrap(CGContext(data: nil, width: Int(bounds.width), height: Int(bounds.height),
                                             bitsPerComponent: 8, bytesPerRow: Int(bounds.width) * 4,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        page.draw(with: .mediaBox, to: canvas)
        let data = try XCTUnwrap(canvas.data).assumingMemoryBound(to: UInt8.self)
        var mark = CGRect.null
        for y in 0..<Int(bounds.height) {
            for x in 0..<Int(bounds.width) where x < 166 || x > 670 {
                let i = (y * Int(bounds.width) + x) * 4
                if data[i] > 170, data[i + 1] < 60, data[i + 2] > 150 {
                    mark = mark.union(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
        return mark.isNull ? nil : mark
    }

    private func logo(_ type: UTType, width: Int, height: Int) throws -> URL {
        let url = directory.appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(try XCTUnwrap(type.preferredFilenameExtension))
        let canvas = try XCTUnwrap(CGContext(data: nil, width: width, height: height,
                                             bitsPerComponent: 8, bytesPerRow: width * 4,
                                             space: CGColorSpaceCreateDeviceRGB(),
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        canvas.setFillColor(red: 0.85, green: 0, blue: 0.78, alpha: 1)
        canvas.fill(CGRect(x: width / 10, y: height / 10, width: width * 8 / 10, height: height * 8 / 10))
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(canvas.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return url
    }
}
