import Foundation
import PlanEngine

final class MarkupCopy {
    struct Mark {
        let width, height: Int
        let bounds: [Int32]
        let message: String
        let color: [UInt8]
    }

    private var pages: [Int: [Mark]] = [:]
    private var skipped: [String] = []

    func skip(_ sheet: String) {
        skipped.append(sheet + " · no reliable page match or alignment")
    }

    func append(_ code: String, box: PixelBox, categories: [ReportInk], page: Int, target: Plane,
                registration: Registration, scan: Bool, chronological: Bool) {
        let inverse = registration.pose.inverse
        let corners = [box.x0, box.x1].flatMap { x in
            [box.y0, box.y1].map { y in inverse.point(Double(x), Double(y)) }
        }
        let width = target.width, height = target.height
        guard !scan, !registration.manual, !registration.partialOverlap, !categories.isEmpty,
              corners.allSatisfy({ $0.x >= 0 && $0.x <= Double(width) && $0.y >= 0 && $0.y <= Double(height) }) else {
            skipped.append("\(code) · page \(page + 1) · scan, manual alignment, partial coverage or uncertain position")
            return
        }
        let xs = corners.map(\.x), ys = corners.map(\.y)
        let bounds = PixelBox(Int(floor(xs.min()!)), Int(floor(ys.min()!)), Int(ceil(xs.max()!)), Int(ceil(ys.max()!)))
        for (index, category) in categories.enumerated() {
            let frame = bounds.expanded(by: 8 + index * 6, width: width, height: height)
            let message = "\(code) · \(category.title(chronological: chronological))"
            let mark = Mark(width: width, height: height, bounds: [frame.x0,frame.y0,frame.x1,frame.y1].map(Int32.init),
                            message: message, color: category.rgb)
            pages[page, default: []].append(mark)
        }
    }

    func write(_ source: URL, expected: InputCheck, beside report: URL, chronological: Bool, available: Bool) throws {
        let side = chronological ? "After" : "File B"
        let stem = report.deletingPathExtension().lastPathComponent + " - " + side + " Markups"
        let folder = report.deletingLastPathComponent()
        if !pages.isEmpty {
            do {
                guard available else { throw CompareError.pdfLibrary }
                try expected.verify(source)
                let copy = try PortablePDF(source)
                try expected.verify(source)
                for page in pages.keys.sorted() { try copy.addMarks(pages[page]!, page: page) }
                let bytes = try copy.annotatedData()
                try OutputPublisher.write(bytes, in: folder, stem: stem, ext: "pdf") { temporary in
                    try PortablePDF.validateReport(temporary, pageCount: copy.count)
                    try expected.verify(source)
                }
            } catch CompareError.inputChanged {
                skipped.append("Source changed during export. Compare again before using these findings.")
            } catch {
                skipped.append("Could not save an annotated copy. Check existing files, signatures and PDF restrictions.")
            }
        } else if skipped.isEmpty {
            skipped.append("No findings to annotate.")
        }
        if !skipped.isEmpty {
            let note = (["Source: " + source.lastPathComponent] + skipped).joined(separator: "\n")
            try OutputPublisher.write(Data(note.utf8), in: folder, stem: stem, ext: "txt")
        }
    }
}
