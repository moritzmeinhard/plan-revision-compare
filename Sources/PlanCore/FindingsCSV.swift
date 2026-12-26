import Foundation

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
        do {
            return try OutputPublisher.write(data, in: folder, stem: stem, ext: "csv")
        } catch { throw CompareError.findingsCSV }
    }
}
