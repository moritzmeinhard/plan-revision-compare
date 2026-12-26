import Foundation

public enum CompareError: LocalizedError {
    case selectionCount, inputType, sameFolder, repeatedFile, settings, report
    case noReportViews, noReportContent, findingsCSV, mixedSelection, emptyFolder
    case alignment, noRepair, inputChanged, inputLimit
    case unreadable(String)
    case unsupportedPage(Int)
    case write(Int32)
    case pdfLibrary
    case publish(windowsError: UInt32?)

    public static func diagnostic(for error: Error) -> String {
        if let message = (error as? Self)?.errorDescription { return message }
        let details = error as NSError
        return "Could not complete the comparison (\(details.domain), error \(details.code))."
    }

    public var errorDescription: String? {
        switch self {
        case .selectionCount: return "Select exactly two PDFs or two folders."
        case .mixedSelection: return "Choose two PDF files or two folders together."
        case .emptyFolder: return "Each folder must contain at least one PDF directly inside it."
        case .alignment: return "Check the selected files and pick two matching points far apart on each sheet."
        case .noRepair: return "No further matched sheet pairs need alignment repair."
        case .inputChanged: return "A source PDF changed during comparison. Close the files and compare again."
        case .inputLimit: return "Each input PDF must be at most 256 MiB and 250 pages. Split larger sets before comparing."
        case .inputType: return "Select two regular PDF files."
        case .sameFolder: return "Place both PDF files in the same folder."
        case .repeatedFile: return "Select two different PDF files."
        case .unreadable(let name): return "Could not open “\(name)” as an unlocked PDF with at least one page."
        case .unsupportedPage(let page): return "Could not render PDF page \(page)."
        case .settings: return "Could not read the report settings."
        case .noReportViews:
            return "Enable at least one report view in Plan Revision Compare."
        case .noReportContent:
            return "None of the selected views are available for these PDFs. Enable Overview or another view in Plan Revision Compare."
        case .report: return "Could not create the PDF report."
        case .findingsCSV: return "The PDF report was created, but the findings CSV could not be saved beside it."
        case .pdfLibrary: return "Could not load PDFium. Keep the PDF library next to the worker."
        case .publish(let windowsError):
            let detail = windowsError.map { " (Windows error \($0))" } ?? ""
            return "Could not save the report beside the source PDFs. Check folder permissions and the file system\(detail)."
        case .write(let code):
            if code == EACCES || code == EPERM || code == EROFS {
                return "Write permission is required in the source folder."
            }
            return "Could not save the report in the source folder (error \(code))."
        }
    }
}

public struct PlanSelection {
    public let a: URL
    public let b: URL
    public let labels: [String]
    public let folder: URL

    init(folderA: URL, folderB: URL, output: URL) {
        a = folderA
        b = folderB
        folder = output
        labels = ["File A", "File B"]
        hasChronology = false
    }
    public let hasChronology: Bool

    public init(paths: [String]) throws {
        guard paths.count == 2 else { throw CompareError.selectionCount }
        let urls = paths.map { URL(fileURLWithPath: $0).standardizedFileURL }
        guard urls.allSatisfy({ $0.pathExtension.lowercased() == "pdf" }) else { throw CompareError.inputType }
        guard urls[0] != urls[1] else { throw CompareError.repeatedFile }
        guard urls[0].deletingLastPathComponent() == urls[1].deletingLastPathComponent() else {
            throw CompareError.sameFolder
        }
        folder = urls[0].deletingLastPathComponent()
        let sorted = urls.sorted { $0.lastPathComponent < $1.lastPathComponent }
        if let r0 = Self.revision(sorted[0]), let r1 = Self.revision(sorted[1]),
           r0.stem == r1.stem, r0.kind == r1.kind, r0.rank != r1.rank {
            (a, b) = r0.rank < r1.rank ? (sorted[0], sorted[1]) : (sorted[1], sorted[0])
            hasChronology = true
            labels = ["Before", "After"]
        } else {
            (a, b) = (sorted[0], sorted[1])
            hasChronology = false
            labels = ["File A", "File B"]
        }
    }

    private static func revision(_ file: URL) -> (stem: String, kind: Int, rank: Int)? {
        let name = file.deletingPathExtension().lastPathComponent.lowercased()
        let expression = #/^(.*?)[ _.-]+(?:revision|rev)[ _.-]*([0-9]{1,6}|[a-z])$/#
        guard let match = name.wholeMatch(of: expression), !match.1.isEmpty else { return nil }
        if let number = Int(match.2) { return (String(match.1), 0, number) }
        guard let letter = match.2.first?.asciiValue else { return nil }
        return (String(match.1), 1, Int(letter))
    }
}
