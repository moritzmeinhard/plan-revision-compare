import Foundation
import PDFiumBridge

/// PDFium imports each used source page once. The portable writer can then
/// reference the same form at different scales and with different clips.
final class PlanForms {
    private let library = prc_forms_create()
    private let sources: [PortablePDF]
    private var cache = [[Int: Int](), [Int: Int]()]

    init(_ a: PortablePDF, _ b: PortablePDF) { sources = [a, b] }
    deinit { if let library { prc_close_document(library) } }

    func slot(side: Int, index: Int) throws -> Int? {
        guard let library else { return nil }
        if let n = cache[side][index] { return n == 0 ? nil : n }
        let n = sources[side].importForm(index, into: library)
        guard n >= 0 else { throw CompareError.report }
        cache[side][index] = n
        return n == 0 ? nil : n
    }

    struct Prefix {
        var bytes = Data()
        var offsets = [0]
        var objects = [Int]()
    }

    // Read only the classic xref and the synthetic 1x1 holder pages emitted
    // by the bundled PDFium writer. Never search arbitrary input streams for
    // object numbers. Reject an unexpected serialization before publication.
    func prefix() throws -> Prefix {
        guard let library, prc_pages(library) > 0 else { return Prefix() }
        var length = 0
        guard let pointer = prc_copy(library, &length) else { throw CompareError.report }
        defer { prc_free(pointer) }
        let data = Data(bytesNoCopy: pointer, count: length, deallocator: .none)
        guard let marker = data.suffix(128).range(of: Data("startxref".utf8), options: .backwards),
              let token = String(decoding: data[marker.upperBound...], as: UTF8.self)
                .split(whereSeparator: \.isWhitespace).first,
              let start = Int(token), start > 0, start < length,
              let trailer = data[start...].range(of: Data("trailer".utf8)) else { throw CompareError.report }
        let fields = String(decoding: data[start..<trailer.lowerBound], as: UTF8.self)
            .split(whereSeparator: \.isWhitespace)
        guard fields.count >= 6, fields[0] == "xref", fields[1] == "0",
              Int(fields[2]) == (fields.count - 3) / 3, fields.count.isMultiple(of: 3)
        else { throw CompareError.report }
        var result = Prefix(bytes: data.subdata(in: 0..<start))
        for i in stride(from: 6, to: fields.count, by: 3) {
            guard fields[i+2] == "n", let offset = Int(fields[i]), offset > result.offsets.last!,
                  offset < start else { throw CompareError.report }
            result.offsets.append(offset)
        }
        func dictionary(_ id: Int) throws -> String {
            guard id > 0 && id < result.offsets.count else { throw CompareError.report }
            let end = id+1 < result.offsets.count ? result.offsets[id+1] : start
            return String(decoding: data[result.offsets[id]..<end].prefix(32768), as: UTF8.self)
        }
        let tree = try dictionary(2)
        guard let kids = tree.firstMatch(of: #/\/Kids\s*\[([^\]]*)\]/#) else { throw CompareError.report }
        for kid in kids.1.matches(of: #/(\d+)\s+0\s+R/#) {
            guard let page = Int(kid.1),
                  let ref = try dictionary(page).firstMatch(of: #/\/XObject\s*<<\s*\/\w+\s+(\d+)\s+0\s+R/#),
                  let form = Int(ref.1), form > 0, form < result.offsets.count else { throw CompareError.report }
            result.objects.append(form)
        }
        guard result.objects.count == Int(prc_pages(library)) else { throw CompareError.report }
        return result
    }
}
