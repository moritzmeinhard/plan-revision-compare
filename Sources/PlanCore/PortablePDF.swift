import Foundation
import PDFiumBridge
import PlanEngine

struct PortableSheet {
    let index: Int
    let label: String?
    let scan: Bool
    let pageSize: CGSize
    let descriptor: SheetDescriptor
    var name: String { label.map { "\($0) (p. \(index + 1))" } ?? "p. \(index + 1)" }
}

final class PortablePDF {
    private let bytes: UnsafeMutableRawPointer
    private let document: UnsafeMutableRawPointer
    let count: Int

    init(_ url: URL) throws {
        let v = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard v.isRegularFile == true, v.isSymbolicLink != true,
              let size = v.fileSize, size > 0, size <= 256 * 1024 * 1024 else { throw CompareError.inputType }
        let input = try Data(contentsOf: url, options: .mappedIfSafe)
        guard !input.isEmpty, input.count <= 256 * 1024 * 1024 else { throw CompareError.inputType }
        let copy = UnsafeMutableRawPointer.allocate(byteCount: input.count, alignment: 16)
        input.copyBytes(to: copy.assumingMemoryBound(to: UInt8.self), count: input.count)
        guard let doc = prc_document(copy, input.count) else {
            copy.deallocate(); throw CompareError.unreadable(url.lastPathComponent)
        }
        let n = Int(prc_pages(doc))
        guard (1...250).contains(n) else {
            prc_close_document(doc); copy.deallocate(); throw CompareError.unreadable(url.lastPathComponent)
        }
        document = doc; bytes = copy; count = n
    }

    static func validateReport(_ url: URL, pageCount: Int) throws {
        // The generated report can have more pages than either input.
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        try data.withUnsafeBytes { bytes in
            guard let start = bytes.baseAddress, let doc = prc_document(start, bytes.count) else {
                throw CompareError.report
            }
            defer { prc_close_document(doc) }
            guard Int(prc_pages(doc)) == pageCount else { throw CompareError.report }
        }
    }

    deinit { prc_close_document(document); bytes.deallocate() }

    private func withPage<T>(_ index: Int, _ body: (UnsafeMutableRawPointer) throws -> T) throws -> T {
        guard let page = prc_page(document, Int32(index)) else {
            throw CompareError.unsupportedPage(index + 1)
        }
        defer { prc_close_page(page) }
        return try body(page)
    }

    func importForm(_ index: Int, into library: UnsafeMutableRawPointer) -> Int {
        Int(prc_forms_add(library, document, Int32(index)))
    }

    func addMarks(_ marks: [MarkupCopy.Mark], page index: Int) throws {
        try withPage(index) { page in
            for mark in marks {
                let message = Array(mark.message.utf16) + [0]
                guard prc_mark(page, Int32(mark.width), Int32(mark.height), mark.bounds, message, mark.color) == 1
                else { throw CompareError.report }
            }
        }
    }

    func annotatedData() throws -> Data {
        var length = 0
        guard let buffer = prc_copy(document, &length) else { throw CompareError.report }
        defer { prc_free(buffer) }
        return Data(bytes: buffer, count: length)
    }

    func index() throws -> [PortableSheet] {
        try (0..<count).map { i in
            try withPage(i) { page in
                var buffer = [UInt16](repeating: 0, count: 16_002)
                let n = buffer.withUnsafeMutableBufferPointer {
                    prc_label(document, Int32(i), $0.baseAddress, $0.count)
                }
                let candidate = String(decoding: buffer.prefix(Int(n)), as: UTF16.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let label: String?
                if !candidate.isEmpty, candidate.count <= 40, candidate != String(i + 1) {
                    label = candidate
                } else {
                    let expression = #/(?im)(?:^|[ \t])(?:blatt|sheet|plannr\.?)[ \t:#]+([a-z0-9][a-z0-9._/-]{0,28})[ \t]*$/#
                    let m = buffer.withUnsafeMutableBufferPointer { prc_text(page, $0.baseAddress, $0.count) }
                    let txt = String(decoding: buffer.prefix(Int(m)), as: UTF16.self)
                        .replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
                    let labels = Set(txt.matches(of: expression).map { String($0.1).uppercased() })
                    label = labels.count == 1 ? labels.first : nil
                }
                let scan = prc_large_image(page) != 0
                let sample = try Self.render(page, index: i, edge: 480).normalized(scan: scan)
                return PortableSheet(index: i, label: label, scan: scan,
                    pageSize: CGSize(width: prc_width(page), height: prc_height(page)),
                    descriptor: SheetDescriptor(label: label?.uppercased(), fingerprint: Fingerprint(sample, scan: scan)))
            }
        }
    }

    func render(_ i: Int, edge: Int = 2304) throws -> Plane {
        try withPage(i) { try Self.render($0, index: i, edge: edge) }
    }

    func geometry(_ index: Int, edge: Int = 2304) -> Plane? {
        try? withPage(index) { page -> Plane? in
            guard prc_hide_simple_text(page) == 1 else { return nil }
            return try Self.render(page, index: index, edge: edge)
        }
    }

    func nativeText(_ index: Int, matching full: Plane) -> NativePageText? {
        try? withPage(index) { page -> NativePageText? in
            let capacity = 2000, stride = 66
            var values = [UInt16](repeating: 0, count: capacity * stride)
            var bounds = [Int32](repeating: 0, count: capacity * 4)
            let count = values.withUnsafeMutableBufferPointer { v in
                bounds.withUnsafeMutableBufferPointer { b in
                    Int(prc_text_objects(page, Int32(full.width), Int32(full.height), v.baseAddress, b.baseAddress,
                                         capacity, stride))
                }
            }
            guard count > 0, prc_hide_simple_text(page) == 1 else { return nil }
            let geometry = try Self.render(page, index: index, edge: max(full.width, full.height))
            guard geometry.width == full.width, geometry.height == full.height else { return nil }
            let runs: [NativePageText.Run] = (0..<count).compactMap { i in
                let l = Int(bounds[4*i]), t = Int(bounds[4*i+1])
                let r = Int(bounds[4*i+2]), b = Int(bounds[4*i+3])
                guard l >= 0, t >= 0, r <= full.width, b <= full.height, r > l, b > t else { return nil }
                let codeUnits = values[(i*stride)..<((i+1)*stride)].prefix { $0 != 0 }
                let value = !codeUnits.isEmpty && codeUnits.allSatisfy { (32...126).contains($0) }
                    ? String(decoding: codeUnits, as: UTF16.self).trimmingCharacters(in: .whitespaces) : ""
                return .init(value: value, box: PixelBox(l, t, r, b))
            }
            return NativePageText(full: full, geometry: geometry, runs: runs)
        }
    }

    private static func render(_ page: UnsafeMutableRawPointer, index: Int, edge: Int) throws -> Plane {
        let a = prc_width(page), b = prc_height(page), e = max(a,b)
        guard a.isFinite, b.isFinite, a > 0, b > 0, a/e > 0.0001, b/e > 0.0001 else {
            throw CompareError.unsupportedPage(index + 1)
        }
        let w = max(1, Int((a/e * Double(edge)).rounded()))
        let h = max(1, Int((b/e * Double(edge)).rounded()))
        var samples = [UInt8](repeating: 255, count: w*h)
        let result = samples.withUnsafeMutableBufferPointer { prc_gray(page, Int32(w), Int32(h), $0.baseAddress) }
        guard result != 0 else { throw CompareError.unsupportedPage(index + 1) }
        return Plane(width: w, height: h, pixels: samples)
    }
}
