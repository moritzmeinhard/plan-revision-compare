import CoreGraphics
import CoreText
import Foundation

guard CommandLine.arguments.count == 2 else {
    fatalError("Usage: swift Scripts/smoke-fixtures.swift <output-directory>")
}
let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
let frame = CGRect(x: 0, y: 0, width: 720, height: 480)

func label(_ value: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, in pdf: CGContext) {
    let attributes: [NSAttributedString.Key: Any] = [
        .init(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, size, nil),
        .init(kCTForegroundColorAttributeName as String): CGColor(gray: 0.1, alpha: 1)
    ]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: value, attributes: attributes))
    pdf.textPosition = CGPoint(x: x, y: y)
    CTLineDraw(line, pdf)
}

func segment(_ start: CGPoint, _ end: CGPoint, in pdf: CGContext) {
    pdf.move(to: start)
    pdf.addLine(to: end)
    pdf.strokePath()
}

func sheet(_ number: Int, revision: Int, in pdf: CGContext) {
    pdf.beginPDFPage(nil)
    pdf.setStrokeColor(gray: 0.09, alpha: 1)
    pdf.setLineWidth(0.65)
    pdf.stroke(frame.insetBy(dx: 30, dy: 28))
    pdf.stroke(CGRect(x: 514, y: 28, width: 176, height: 45))
    label("SYNTHETIC SAMPLE PLAN", 56, 433, 11, in: pdf)
    label("Sheet A-\(number)", 524, 51, 13, in: pdf)
    label(number == 101 ? "Floor Plan" : "Diagram", 524, 36, 9, in: pdf)
    if number == 101 {
        pdf.setLineWidth(2.5)
        pdf.stroke(CGRect(x: 127, y: 127, width: 465, height: 216))
        pdf.setLineWidth(1.7)
        segment(CGPoint(x: 310, y: 127), CGPoint(x: 310, y: 245), in: pdf)
        segment(CGPoint(x: 127, y: 245), CGPoint(x: 391, y: 245), in: pdf)
        segment(CGPoint(x: 432, y: 245), CGPoint(x: 592, y: 245), in: pdf)
        segment(CGPoint(x: 398, y: 245), CGPoint(x: 398, y: 342), in: pdf)
        label("Room 01", 174, 286, 12, in: pdf)
        label("Room 02", 475, 286, 12, in: pdf)
        label("Room 03", 185, 183, 12, in: pdf)
        label("Room 04", 393, 183, 12, in: pdf)
        pdf.setLineWidth(0.5)
        for x in [127.0, 310.0, 592.0] {
            segment(CGPoint(x: x, y: 98), CGPoint(x: x, y: 123), in: pdf)
        }
        segment(CGPoint(x: 117, y: 109), CGPoint(x: 602, y: 109), in: pdf)
        label(revision == 1 ? "250" : "290", 196, 114, 13, in: pdf)
        label("615", 442, 114, 13, in: pdf)
        let partition = revision == 1 ? 524.0 : 505.0
        pdf.setLineWidth(1.7)
        segment(CGPoint(x: partition, y: 128), CGPoint(x: partition, y: 207), in: pdf)
        if revision == 2 {
            pdf.setLineWidth(0.35)
            segment(CGPoint(x: 462, y: 309), CGPoint(x: 530, y: 309), in: pdf)
        }
    } else {
        pdf.setLineWidth(1.2)
        for index in 0..<7 {
            let rect = CGRect(x: 123 + index * 36, y: 92 + index * 16,
                              width: 245 - index * 14, height: 156)
            if number == 103 { pdf.strokeEllipse(in: rect) }
            else { pdf.stroke(rect.offsetBy(dx: number == 104 ? 55 : 0, dy: 0)) }
        }
        label(number == 102 ? "Section" : "Detail", 91, 77, 11, in: pdf)
    }
    pdf.endPDFPage()
}

for revision in 1...2 {
    let output = directory.appendingPathComponent("Sample Plan REV-\(revision).pdf")
    var bounds = frame
    guard let pdf = CGContext(output as CFURL, mediaBox: &bounds, nil) else {
        fatalError("Cannot write to the output directory.")
    }
    for number in revision == 1 ? [101, 102, 103] : [102, 101, 104] {
        sheet(number, revision: revision, in: pdf)
    }
    pdf.closePDF()
}
