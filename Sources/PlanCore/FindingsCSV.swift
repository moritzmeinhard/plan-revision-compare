import Foundation
#if os(Windows)
import PDFiumBridge
import WinSDK
#elseif canImport(Darwin)
import Darwin
#endif

/// Stores the numbered findings, independently of which views are enabled in the PDF.
final class FindingsCSV {
    private var data = Data("\u{FEFF}Sheet,Finding,Change type,Status,Comment\r\n".utf8)

    func append(sheet: String, finding: String, categories: [ReportInk], chronological: Bool) {
        let type = categories.map { $0.title(chronological: chronological) }.joined(separator: "; ")
        let line = [sheet, finding, type, "", ""].map(Self.cell).joined(separator: ",") + "\r\n"
        data.append(contentsOf: line.utf8)
    }

    /// CSV quoting alone does not stop a spreadsheet from interpreting a cell as a formula.
    private static func cell(_ value: String) -> String {
        let ignored = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)
            .union(CharacterSet(charactersIn: "\u{FEFF}"))
        let first = value.unicodeScalars.first { !ignored.contains($0) }
        let dangerous = first.map { "=+-@＝＋－＠".unicodeScalars.contains($0) } ?? false
        let controlPrefix = value.hasPrefix("\t") || value.hasPrefix("\r") || value.hasPrefix("\n")
        let safeValue = dangerous || controlPrefix ? "'" + value : value
        return "\"" + safeValue.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    func write(beside report: URL) throws -> URL {
        let folder = report.deletingLastPathComponent()
        let stem = report.deletingPathExtension().lastPathComponent + " - Findings"
        let fm = FileManager.default
        let temporary = folder.appendingPathComponent(".Plan Findings-\(UUID().uuidString).tmp")
        do {
            try data.write(to: temporary, options: .withoutOverwriting)
        } catch { throw CompareError.findingsCSV }
        defer { try? fm.removeItem(at: temporary) }
        for occurrence in 1...100_000 {
            let suffix = occurrence == 1 ? "" : " \(occurrence)"
            let target = folder.appendingPathComponent(stem + suffix + ".csv")
            #if os(Windows)
            let result = temporary.withUnsafeFileSystemRepresentation { source in
                target.withUnsafeFileSystemRepresentation { destination -> UInt32 in
                    guard let source, let destination else { return UInt32(ERROR_INVALID_NAME) }
                    return prc_publish(source, destination)
                }
            }
            switch result {
            case UInt32(ERROR_SUCCESS): return target
            case UInt32(ERROR_ALREADY_EXISTS), UInt32(ERROR_FILE_EXISTS): continue
            default: throw CompareError.findingsCSV
            }
            #elseif canImport(Darwin)
            let result = temporary.withUnsafeFileSystemRepresentation { source in
                target.withUnsafeFileSystemRepresentation { destination -> Int32 in
                    guard let source, let destination else { return -1 }
                    return renamex_np(source, destination, UInt32(RENAME_EXCL))
                }
            }
            if result == 0 { return target }
            if errno != EEXIST { throw CompareError.findingsCSV }
            #else
            do { try fm.linkItem(at: temporary, to: target); return target }
            catch {
                let details = error as NSError
                if (details.domain == NSCocoaErrorDomain && details.code == CocoaError.fileWriteFileExists.rawValue)
                    || fm.fileExists(atPath: target.path) { continue }
                throw CompareError.findingsCSV
            }
            #endif
        }
        throw CompareError.findingsCSV
    }
}
