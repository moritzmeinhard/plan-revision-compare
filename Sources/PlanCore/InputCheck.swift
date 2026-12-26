import Foundation
#if os(Windows)
import PDFiumBridge
#endif

/// Detect ordinary replacement and concurrent saves across analysis, rendering
/// and markup. Metadata is a consistency check, not a document signature.
struct InputCheck: Equatable {
    static let maxBytes = 256 * 1024 * 1024
    static let maxPages = 250
    private let volume, file, size: UInt64
    #if os(Windows)
    private let modified: UInt64
    #else
    private let modified: Date
    #endif

    init(_ url: URL) throws {
        #if os(Windows)
        var values = [UInt64](repeating: 0, count: 4)
        let ok = url.withUnsafeFileSystemRepresentation { path in
            path.map { prc_file_info($0, &values) } ?? 0
        }
        guard ok == 1 else { throw CompareError.inputType }
        (volume, file, size, modified) = (values[0], values[1], values[2], values[3])
        #else
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attrs[.type] as? FileAttributeType == .typeRegular,
              let device = attrs[.systemNumber] as? NSNumber,
              let inode = attrs[.systemFileNumber] as? NSNumber,
              let bytes = attrs[.size] as? NSNumber,
              let date = attrs[.modificationDate] as? Date else { throw CompareError.inputType }
        (volume, file, size, modified) = (device.uint64Value, inode.uint64Value, bytes.uint64Value, date)
        #endif
        guard size <= Self.maxBytes else { throw CompareError.inputLimit }
    }

    func verify(_ url: URL) throws {
        guard (try? Self(url)) == self else { throw CompareError.inputChanged }
    }

    static func pair(_ selection: PlanSelection) throws -> (InputCheck, InputCheck) {
        let a = try Self(selection.a), b = try Self(selection.b)
        guard a.volume != b.volume || a.file != b.file else { throw CompareError.repeatedFile }
        return (a, b)
    }
}
