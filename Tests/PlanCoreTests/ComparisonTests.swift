import CoreGraphics
import CoreText
import Foundation
import PDFKit
import PlanEngine
import XCTest
@testable import PlanCore

final class ComparisonTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    func testIdenticalPagesAndNumberChange() throws {
        let a = try write("Sample REV-1", [Sheet(7)])
        let b = try write("Sample REV-2", [Sheet(7)])
        let first = try report(a, b)
        XCTAssertTrue(first.contains("No visible differences"))
        XCTAssertEqual(first.url.lastPathComponent, "Plan Comparison.pdf")
        let pdf = try XCTUnwrap(PDFDocument(url: first.url))
        XCTAssertEqual(pdf.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String, "Plan Comparison")
        for heading in ["Sheet", "Comparison", "Findings", "Report", "Before", "After"] {
            XCTAssertTrue(first.contains(heading), first.text)
        }
        let before = try Data(contentsOf: first.url)
        try writePlan(b, [Sheet(9)])
        let second = try report(a, b)
        XCTAssertTrue(second.contains("F01"))
        XCTAssertTrue(second.contains("Detail Views"))
        XCTAssertTrue(second.contains("Unchanged"), second.text)
        XCTAssertEqual(second.url.lastPathComponent, "Plan Comparison 2.pdf")
        XCTAssertEqual(try Data(contentsOf: first.url), before)
    }

    func testThinLineChangeAndSourceIntegrity() throws {
        let a = try write("East Floor Plan", [Sheet(7)])
        var edited = Sheet(7)
        edited.thinLine = true
        let b = try write("West Floor Plan", [edited])
        let source = try Data(contentsOf: b)
        let result = try report(a, b)
        XCTAssertTrue(result.contains("F01"))
        XCTAssertTrue(result.contains("File A"))
        XCTAssertTrue(result.contains("File B only"), result.text)
        XCTAssertFalse(result.contains("Added"), result.text)
        XCTAssertEqual(try Data(contentsOf: b), source)
    }

    func testVisibleRevisionFieldAndNearbyPlanEditsRemainFindings() throws {
        var before = Sheet(7)
        before.revisionField = 1
        var after = before
        after.revisionField = 2
        let a = try write("Title Block REV-1", [before])
        let b = try write("Title Block REV-2", [after])
        let revisionOnly = try report(a, b)
        XCTAssertTrue(revisionOnly.contains("F01"), revisionOnly.text)
        XCTAssertFalse(revisionOnly.contains("F02"), revisionOnly.text)

        after.nearRevisionNote = "DN 32 ⌀"
        var mixed = Sheet(9)
        mixed.revisionField = after.revisionField
        mixed.nearRevisionNote = after.nearRevisionNote
        try writePlan(b, [mixed])
        let mixedResult = try report(a, b)
        XCTAssertTrue(mixedResult.contains("F01"), mixedResult.text)
        XCTAssertTrue(mixedResult.contains("F02"), mixedResult.text)
        XCTAssertTrue(mixedResult.contains("Added"), mixedResult.text)
    }

    func testFocusedExcerptsPreserveScaleAndContextAtSheetEdges() {
        let aspect = 1.8
        let boxes = [PixelBox(1, 150, 7, 160), PixelBox(600, 1, 620, 12),
                     PixelBox(598, 80, 600, 290), PixelBox(3, 452, 636, 460)]
        for box in boxes {
            let old = box.expanded(by: max(32, max(box.width, box.height) / 5), width: 640, height: 460)
            let crop = box.excerpt(inWidth: 640, height: 460, paneAspect: aspect)
            XCTAssertTrue(crop.x0 >= 0 && crop.y0 >= 0 && crop.x1 <= 640 && crop.y1 <= 460)
            XCTAssertTrue(crop.x0 <= old.x0 && crop.x1 >= old.x1 && crop.y0 <= old.y0 && crop.y1 >= old.y1)
            XCTAssertGreaterThan(crop.width * crop.height, old.width * old.height)
            XCTAssertLessThanOrEqual(crop.width, old.width * 2)
            XCTAssertLessThanOrEqual(crop.height, old.height * 2)
            XCTAssertEqual(min(aspect / Double(old.width), 1 / Double(old.height)),
                           min(aspect / Double(crop.width), 1 / Double(crop.height)), accuracy: 1e-10)
        }
    }

    func testWallLegendEdgeDimensionAndRevisionRetainLinkedExcerpts() throws {
        var old = Sheet(7)
        old.detailX = 398
        old.nearRevisionNote = "FD30"
        old.edgeDimension = "900"
        old.revisionField = 1
        let a = try write("Focus REV-1", [old])
        for change: (inout Sheet) -> Void in [
            { $0.detailX = 417 }, { $0.nearRevisionNote = "FD60" },
            { $0.edgeDimension = "950" }, { $0.revisionField = 2 }
        ] {
            var edited = old
            change(&edited)
            let b = try write("Focus REV-2", [edited])
            let pdf = try XCTUnwrap(PDFDocument(url: try report(a, b).url))
            let overlay = try XCTUnwrap(pdf.page(at: 1))
            let markers = overlay.annotations.filter { $0.type == "Link" && $0.bounds.minY > 50 }
            XCTAssertFalse(markers.isEmpty)
            for marker in markers {
                // PDFKit also selects underlying drawing text behind opaque tags.
                let label = try XCTUnwrap(overlay.selection(for: marker.bounds)?.string)
                let code = String(try XCTUnwrap(label.firstMatch(of: #/F[0-9]+/#)).output)
                let detail = try XCTUnwrap((marker.destination ?? (marker.action as? PDFActionGoTo)?.destination)?.page)
                XCTAssertTrue(detail.annotations.contains { link in
                    detail.selection(for: link.bounds)?.string == code &&
                    (link.destination ?? (link.action as? PDFActionGoTo)?.destination)?.page === overlay
                }, code)
            }
        }
    }

    func testManualAlignmentMapsTwoLandmarksAndRejectsDegeneratePairs() throws {
        let plane = Plane(width: 100, height: 100, pixels: Array(repeating: 255, count: 10000))
        let points = [0.2, 0.2, 0.2, 0.8, 0.25, 0.75, 0.75, 0.75]
        let result = try XCTUnwrap(RegistrationSearch.manual(plane, plane, points: points))
        XCTAssertTrue(result.manual)
        XCTAssertEqual(result.pose.scale, 1.2, accuracy: 1e-8)
        let mapped = result.pose.point(50, 50)
        XCTAssertEqual(mapped.x, 50, accuracy: 1e-8)
        XCTAssertEqual(mapped.y, 50, accuracy: 1e-8)
        XCTAssertNil(RegistrationSearch.manual(plane, plane, points: Array(repeating: 0.5, count: 8)))
        XCTAssertNil(RegistrationSearch.manual(plane, plane, points: [.nan] + points.dropFirst()))
    }

    func testMovedRotatedScaledAndCropped() throws {
        let a = try write("Test REV-A", [Sheet(7)])
        var changed = Sheet(7)
        changed.transform = CGAffineTransform(translationX: 27, y: -11)
            .rotated(by: 0.035).scaledBy(x: 0.91, y: 0.91)
        changed.crop = CGRect(x: 20, y: 15, width: 590, height: 420)
        let b = try write("Test REV-B", [changed])
        let result = try report(a, b)
        XCTAssertTrue(result.contains("Sheets aligned"))
        XCTAssertTrue(result.contains("Only the overlapping area was compared"))
        XCTAssertTrue(result.contains("No visible differences"), result.text)
    }

    func testPageReorderAdditionalAndRemovedByLabel() throws {
        let a = try write("Set REV-1", [Sheet(7, label: "A-10"), Sheet(7, label: "A-20", design: 1),
                                       Sheet(7, label: "A-30", design: 2)])
        let b = try write("Set REV-2", [Sheet(7, label: "A-20", design: 1), Sheet(7, label: "A-10"),
                                       Sheet(7, label: "A-40", design: 3)])
        let result = try report(a, b)
        XCTAssertTrue(result.contains("A-10 (p. 1) ↔ A-10 (p. 2)"), result.text)
        XCTAssertTrue(result.contains("A-20 (p. 2) ↔ A-20 (p. 1)"))
        XCTAssertTrue(result.contains("Removed"))
        XCTAssertTrue(result.contains("Added"))
    }

    func testVisualMatchingWithoutLabelsAndDuplicateAmbiguity() throws {
        let a = try write("A", [Sheet(8, label: nil), Sheet(3, label: nil, design: 1)])
        let b = try write("B", [Sheet(3, label: nil, design: 1), Sheet(8, label: nil)])
        let result = try report(a, b)
        XCTAssertTrue(result.contains("p. 1 ↔ p. 2"), result.text)
        XCTAssertTrue(result.contains("p. 2 ↔ p. 1"))
        try writePlan(b, [Sheet(8, label: nil), Sheet(8, label: nil)])
        let ambiguous = try report(a, b)
        XCTAssertTrue(ambiguous.contains("Sheet match uncertain"), ambiguous.text)
    }

    func testSkewedFaintScanMixedWithVector() throws {
        let a = try write("Scan REV-1", [Sheet(7)])
        var scan = Sheet(9)
        scan.scan = true
        scan.transform = CGAffineTransform(translationX: 13, y: -14).rotated(by: 0.029)
        let b = try write("Scan REV-2", [scan])
        let result = try report(a, b)
        XCTAssertTrue(result.contains("Scan"), result.text)
        XCTAssertTrue(result.contains("Sheets aligned"), result.text)
        XCTAssertTrue(result.contains("possible finding"), result.text)
        XCTAssertFalse(result.contains("Changed"), result.text)
        XCTAssertTrue(result.contains("F01"), result.text)
    }

    func testUnreliableAlignmentAndOptionalSections() throws {
        let a = try write("Sample REV-1", [Sheet(7)])
        let b = try write("Sample REV-2", [Sheet(9, design: 3)])
        let result = try report(a, b)
        XCTAssertTrue(result.contains("Alignment uncertain"), result.text)
        XCTAssertFalse(result.contains("F01"))
        try writePlan(b, [Sheet(9)])
        let options = ReportOptions(differencesOnly: true, fullSheets: true)
        let optional = try report(a, b, options: options)
        XCTAssertTrue(optional.contains("Differences Only"))
        XCTAssertTrue(optional.contains("Full Sheets"))
    }

    func testQuarterTurnWithPDFRotationAndNoLabels() throws {
        let a = try write("A", [Sheet(7, label: nil)])
        let b = try write("B", [Sheet(7, label: nil)])
        let document = try XCTUnwrap(PDFDocument(url: b))
        let page = try XCTUnwrap(document.page(at: 0))
        page.rotation = 90
        try XCTUnwrap(document.dataRepresentation()).write(to: b, options: .atomic)
        let result = try report(a, b)
        XCTAssertTrue(result.contains("Sheets aligned"), result.text)
        XCTAssertTrue(result.contains("No visible differences"), result.text)
    }

    func testIdenticalBlankFileAndReportLinks() throws {
        let a = directory.appendingPathComponent("A.pdf")
        let b = directory.appendingPathComponent("B.pdf")
        var frame = CGRect(x: 0, y: 0, width: 400, height: 300)
        let blank = try XCTUnwrap(CGContext(a as CFURL, mediaBox: &frame, nil))
        blank.beginPDFPage(nil)
        blank.endPDFPage()
        blank.closePDF()
        try FileManager.default.copyItem(at: a, to: b)
        XCTAssertTrue(try report(a, b).contains("No visible differences"))

        try writePlan(a, [Sheet(7)])
        try writePlan(b, [Sheet(9)])
        let result = try report(a, b)
        let pdf = try XCTUnwrap(PDFDocument(url: result.url))
        XCTAssertEqual(pdf.pageCount, 3)
        XCTAssertEqual(pdf.page(at: 0)?.annotations.filter { $0.type == "Link" }.count, 1)
        XCTAssertEqual(pdf.page(at: 1)?.annotations.filter { $0.type == "Link" }.count, 2)
    }

    func testAdjacentFindingsHaveIndependentClickableMarkers() throws {
        var old = Sheet(7)
        old.detailX = 398
        var new = Sheet(7)
        new.detailX = 417
        let a = try write("A REV-A", [old])
        let b = try write("A REV-B", [new])
        let result = try report(a, b)
        let pdf = try XCTUnwrap(PDFDocument(url: result.url))
        let page = try XCTUnwrap(pdf.page(at: 1))
        let markers = page.annotations.filter { $0.type == "Link" && $0.bounds.minY > 50 }
        XCTAssertEqual(markers.count, 2)
        XCTAssertTrue(markers.allSatisfy { $0.bounds.width >= 24.9 && $0.bounds.height >= 14.9 },
                      "\(markers.map(\.bounds))")
        if markers.count == 2 { XCTAssertFalse(markers[0].bounds.intersects(markers[1].bounds)) }
    }

    func testInterruptedAndConcurrentPublication() throws {
        enum Interrupted: Error { case expected }
        XCTAssertThrowsError(try SafeExport.write(in: directory) { temporary in
            try Data("partial".utf8).write(to: temporary)
            throw Interrupted.expected
        })
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: directory.path).isEmpty)
        let existing = directory.appendingPathComponent("Plan Comparison.pdf")
        try Data("existing".utf8).write(to: existing)
        let lock = NSLock()
        var results: [Result<URL, Error>] = []
        DispatchQueue.concurrentPerform(iterations: 4) { index in
            let result = Result {
                try SafeExport.write(in: directory) { temporary in
                    try Data("report-\(index)".utf8).write(to: temporary)
                }
            }
            lock.lock()
            results.append(result)
            lock.unlock()
        }
        let outputs = try results.map { try $0.get() }
        XCTAssertEqual(Set(outputs).count, 4)
        XCTAssertEqual(try String(contentsOf: existing, encoding: .utf8), "existing")
        XCTAssertEqual(Set(try outputs.map { try String(contentsOf: $0, encoding: .utf8) }),
                       Set((0..<4).map { "report-\($0)" }))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).count, 5)
    }

    func testReadOnlyFolderAndInvalidPDF() throws {
        let a = try write("A", [Sheet(7)])
        let b = try write("B", [Sheet(9)])
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: directory.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path) }
        XCTAssertThrowsError(try PlanComparison.run(paths: [a.path, b.path], options: .init())) { error in
            XCTAssertTrue(error.localizedDescription.contains("Write permission"), error.localizedDescription)
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        try Data("invalid".utf8).write(to: b)
        XCTAssertThrowsError(try PlanComparison.run(paths: [a.path, b.path], options: .init()))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted(), ["A.pdf", "B.pdf"])
    }

    private func write(_ name: String, _ sheets: [Sheet]) throws -> URL {
        let url = directory.appendingPathComponent(name + ".pdf")
        try writePlan(url, sheets)
        return url
    }

    private func report(_ a: URL, _ b: URL, options: ReportOptions = .init()) throws -> ReportText {
        let url = try PlanComparison.run(paths: [a.path, b.path], options: options)
        let pdf = try XCTUnwrap(PDFDocument(url: url))
        XCTAssertGreaterThanOrEqual(pdf.pageCount, 2)
        return ReportText(url: url, text: (0..<pdf.pageCount).compactMap { pdf.page(at: $0)?.string }.joined(separator: "\n"))
    }

    private struct ReportText {
        let url: URL
        let text: String
        func contains(_ phrase: String) -> Bool { text.contains(phrase) }
    }
}

struct Sheet {
    let number: Int
    var label: String?
    var design: Int
    var thinLine = false
    var scan = false
    var revisionField: Int?
    var nearRevisionNote: String?
    var edgeDimension: String?
    var detailX: CGFloat?
    var transform = CGAffineTransform.identity
    var crop: CGRect?

    init(_ number: Int, label: String? = "A-10", design: Int = 0) {
        self.number = number
        self.label = label
        self.design = design
    }
}

func writePlan(_ destination: URL, _ sheets: [Sheet]) throws {
    var box = CGRect(x: 0, y: 0, width: 640, height: 460)
    let pdf = try XCTUnwrap(CGContext(destination as CFURL, mediaBox: &box, nil))
    for sheet in sheets {
        var crop = sheet.crop ?? box
        let data = withUnsafeBytes(of: &crop) { Data($0) }
        pdf.beginPDFPage([kCGPDFContextCropBox as String: data] as CFDictionary)
        pdf.saveGState()
        if sheet.scan {
            let bitmap = try XCTUnwrap(CGContext(data: nil, width: 1280, height: 920, bitsPerComponent: 8,
                                                  bytesPerRow: 1280, space: CGColorSpaceCreateDeviceGray(),
                                                  bitmapInfo: CGImageAlphaInfo.none.rawValue))
            bitmap.scaleBy(x: 2, y: 2)
            bitmap.setFillColor(gray: 0.94, alpha: 1)
            bitmap.fill(box)
            bitmap.concatenate(sheet.transform)
            draw(sheet, bitmap, tone: 0.68)
            pdf.draw(try XCTUnwrap(bitmap.makeImage()), in: box)
        } else {
            pdf.concatenate(sheet.transform)
            draw(sheet, pdf, tone: 0.06)
        }
        pdf.restoreGState()
        pdf.endPDFPage()
    }
    pdf.closePDF()
}

private func draw(_ sheet: Sheet, _ canvas: CGContext, tone: CGFloat) {
    canvas.setStrokeColor(gray: tone, alpha: 1)
    canvas.setLineWidth(1.7)
    if sheet.design == 3 {
        for index in 0..<6 {
            canvas.strokeEllipse(in: CGRect(x: 45 + index * 36, y: 81 + index * 23, width: 235, height: 145))
        }
    } else {
        canvas.stroke(CGRect(x: 70, y: 88, width: 490, height: 290))
        canvas.stroke(CGRect(x: 75, y: 52, width: 160, height: 25))
        for index in 0..<8 {
            let start = 80 + index * 26
            switch sheet.design {
            case 1:
                canvas.stroke(CGRect(x: 80 + index * 28, y: 172, width: 75, height: 145 + index * 6))
            case 2:
                canvas.move(to: CGPoint(x: 110, y: start))
                canvas.addLine(to: CGPoint(x: 510, y: start + 35))
                canvas.strokePath()
            default:
                canvas.stroke(CGRect(x: 96, y: start + 25, width: 200 + index * 19, height: 19))
            }
        }
        canvas.move(to: CGPoint(x: 511, y: 92))
        canvas.addLine(to: CGPoint(x: 511, y: 277))
        canvas.strokePath()
    }
    if let x = sheet.detailX {
        canvas.setLineWidth(1.7)
        canvas.move(to: CGPoint(x: x, y: 167))
        canvas.addLine(to: CGPoint(x: x, y: 247))
        canvas.strokePath()
    }
    if sheet.thinLine {
        canvas.setLineWidth(0.35)
        canvas.move(to: CGPoint(x: 326, y: 340))
        canvas.addLine(to: CGPoint(x: 490, y: 340))
        canvas.strokePath()
    }
    func text(_ value: String, at x: CGFloat, _ y: CGFloat, size: CGFloat) {
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: value, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, size, nil),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: tone, alpha: 1)
        ]))
        canvas.textPosition = CGPoint(x: x, y: y)
        CTLineDraw(line, canvas)
    }
    if let label = sheet.label { text("Sheet \(label)", at: 85, 60, size: 12) }
    text("Synthetic Floor Plan", at: 75, 397, size: 14)
    text("25\(sheet.number)", at: 418, 317, size: 13)
    if let revision = sheet.revisionField {
        canvas.stroke(CGRect(x: 477, y: 29, width: 73, height: 45))
        text("REVISION", at: 484, 60, size: 9)
        text(String(format: "%02d", revision), at: 484, 40, size: 12)
    }
    if let note = sheet.nearRevisionNote {
        text(note, at: 555, 40, size: 8)
        canvas.strokeEllipse(in: CGRect(x: 558, y: 52, width: 6, height: 6))
    }
    if let dimension = sheet.edgeDimension {
        text(dimension, at: 622, 215, size: 6)
    }
}
