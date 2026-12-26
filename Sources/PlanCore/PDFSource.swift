import CoreGraphics
import Foundation
import PDFKit
import PDFiumBridge
import PlanEngine

struct SheetPage {
    var index: Int
    var designation: String?
    var scan: Bool
    var descriptor: SheetDescriptor

    var name: String {
        if let designation { return "\(designation) (p. \(index + 1))" }
        return "p. \(index + 1)"
    }
}

final class PDFSource {
    let url: URL
    let document: PDFDocument
    let sheets: [SheetPage]
    static let geometryRuntime: Bool = {
        let binary = Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])
        let folder = binary.deletingLastPathComponent()
        let runtime = ["Helpers", "MacOS"].contains(folder.lastPathComponent)
            ? folder.deletingLastPathComponent().appendingPathComponent("Frameworks") : folder
        let library = runtime.appendingPathComponent("libpdfium.dylib")
        return library.withUnsafeFileSystemRepresentation { path in path.map { prc_init($0) != 0 } ?? false }
    }()
    private lazy var geometrySource = Self.geometryRuntime ? try? PortablePDF(url) : nil

    func geometry(_ index: Int, matching plane: Plane) -> Plane? {
        guard let result = geometrySource?.geometry(index), result.width == plane.width,
              result.height == plane.height else { return nil }
        return result
    }

    func nativeText(_ index: Int, matching plane: Plane) -> NativePageText? {
        guard let page = try? reference(index), page.rotationAngle == 0,
              let source = geometrySource, let full = try? source.render(index, edge: max(plane.width, plane.height)),
              full.width == plane.width, full.height == plane.height else { return nil }
        return source.nativeText(index, matching: full)
    }

    init(_ url: URL) throws {
        self.url = url
        _ = try InputCheck(url)
        guard let document = PDFDocument(url: url), !document.isLocked, document.pageCount > 0 else {
            throw CompareError.unreadable(url.lastPathComponent)
        }
        guard document.pageCount <= InputCheck.maxPages else { throw CompareError.inputLimit }
        self.document = document
        self.sheets = []
    }

    private init(url: URL, document: PDFDocument, sheets: [SheetPage]) {
        self.url = url
        self.document = document
        self.sheets = sheets
    }

    func indexed() throws -> PDFSource {
        let pages = try (0..<document.pageCount).map { index in
            guard let page = document.page(at: index), let reference = page.pageRef else {
                throw CompareError.unsupportedPage(index + 1)
            }
            let designation = Self.label(page, index: index)
            let scan = containsLargeImage(reference)
            let sample = try render(index, longEdge: 480).normalized(scan: scan)
            let descriptor = SheetDescriptor(label: designation?.uppercased(),
                                             fingerprint: Fingerprint(sample, scan: scan))
            return SheetPage(index: index, designation: designation, scan: scan, descriptor: descriptor)
        }
        return PDFSource(url: url, document: document, sheets: pages)
    }

    private static func label(_ page: PDFPage, index: Int) -> String? {
        let catalogLabel = page.label?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let catalogLabel, !catalogLabel.isEmpty, catalogLabel != String(index + 1),
           catalogLabel.count <= 40 {
            return catalogLabel
        }
        let expression = #/(?im)^[ \t]*(?:blatt|sheet|plannr\.?)[ \t:#]+([a-z0-9][a-z0-9._/-]{0,28})[ \t]*$/#
        let text = String((page.string ?? "").prefix(16_000))
        let labels = Set(text.matches(of: expression).map { String($0.1).uppercased() })
        return labels.count == 1 ? labels.first : nil
    }

    func reference(_ index: Int) throws -> CGPDFPage {
        guard let page = document.page(at: index)?.pageRef else { throw CompareError.unsupportedPage(index + 1) }
        return page
    }

    func render(_ index: Int, longEdge: Int) throws -> Plane {
        let page = try reference(index)
        let size = try pageSize(page, index: index)
        let scale = Double(longEdge) / max(size.width, size.height)
        let width = max(1, Int((size.width * scale).rounded()))
        let height = max(1, Int((size.height * scale).rounded()))
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        guard let canvas = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                     bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                     bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            throw CompareError.unsupportedPage(index + 1)
        }
        canvas.setFillColor(gray: 1, alpha: 1)
        canvas.fill(rect)
        canvas.interpolationQuality = .high
        drawPage(page, size: size, within: rect, in: canvas)
        guard let data = canvas.data else { throw CompareError.unsupportedPage(index + 1) }
        let pixels = Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: width * height))
        return Plane(width: width, height: height, pixels: pixels)
    }
}

func pageSize(_ reference: CGPDFPage, index: Int) throws -> CGSize {
    let box = reference.getBoxRect(.cropBox)
    guard box.width.isFinite, box.height.isFinite, box.width > 0, box.height > 0,
          min(box.width, box.height) / max(box.width, box.height) > 0.0001,
          (2304 / max(box.width, box.height)).isFinite else {
        throw CompareError.unsupportedPage(index + 1)
    }
    return reference.rotationAngle.isMultiple(of: 180)
        ? box.size : CGSize(width: box.height, height: box.width)
}

/// Quartz's page transform centers a smaller page without scaling it up.
func drawPage(_ page: CGPDFPage, size: CGSize, within rect: CGRect, in canvas: CGContext) {
    canvas.saveGState()
    canvas.clip(to: rect)
    canvas.translateBy(x: rect.minX, y: rect.minY)
    let scale = min(rect.width / size.width, rect.height / size.height)
    canvas.translateBy(x: (rect.width - size.width * scale) / 2,
                       y: (rect.height - size.height * scale) / 2)
    canvas.scaleBy(x: scale, y: scale)
    let logicalBounds = CGRect(origin: .zero, size: size)
    canvas.concatenate(page.getDrawingTransform(.cropBox, rect: logicalBounds,
                                                 rotate: 0, preserveAspectRatio: true))
    canvas.drawPDFPage(page)
    canvas.restoreGState()
}

private func containsLargeImage(_ page: CGPDFPage) -> Bool {
    guard var node = page.dictionary else { return false }
    for _ in 0..<12 {
        var resources: CGPDFDictionaryRef?
        if CGPDFDictionaryGetDictionary(node, "Resources", &resources) {
            return containsLargeImage(resources: resources, depth: 0)
        }
        var parent: CGPDFDictionaryRef?
        guard CGPDFDictionaryGetDictionary(node, "Parent", &parent), let parent else { break }
        node = parent
    }
    return false
}

private func containsLargeImage(resources: CGPDFDictionaryRef?, depth: Int) -> Bool {
    guard depth < 8, let resources else { return false }
    var objects: CGPDFDictionaryRef?
    guard CGPDFDictionaryGetDictionary(resources, "XObject", &objects), let objects else { return false }
    var found = false
    CGPDFDictionaryApplyBlock(objects, { _, object, _ in
        var stream: CGPDFStreamRef?
        guard CGPDFObjectGetValue(object, .stream, &stream), let stream,
              let dictionary = CGPDFStreamGetDictionary(stream) else { return true }
        var subtype: UnsafePointer<CChar>?
        guard CGPDFDictionaryGetName(dictionary, "Subtype", &subtype), let subtype else { return true }
        switch String(cString: subtype) {
        case "Image":
            var width = 0, height = 0
            found = CGPDFDictionaryGetInteger(dictionary, "Width", &width)
                && CGPDFDictionaryGetInteger(dictionary, "Height", &height) && min(width, height) >= 320
        case "Form":
            var nested: CGPDFDictionaryRef?
            if CGPDFDictionaryGetDictionary(dictionary, "Resources", &nested) {
                found = containsLargeImage(resources: nested, depth: depth + 1)
            }
        default: break
        }
        return !found
    }, nil)
    return found
}

extension Plane {
    func grayImage() -> CGImage? {
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                       space: CGColorSpaceCreateDeviceGray(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
