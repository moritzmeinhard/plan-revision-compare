import Foundation
import PDFKit
import PlanEngine

public enum PlanComparison {
    public static func run(paths: [String], options: ReportOptions? = nil,
                           settings: ReportSettingsStore = .current) throws -> URL {
        let selection = try PlanSelection(paths: paths)
        let options = try options ?? settings.loadOptions()
        guard options.hasViews else { throw CompareError.noReportViews }
        let a = try PDFSource(selection.a).indexed()
        let b = try PDFSource(selection.b).indexed()
        let byteIdentical = FileManager.default.contentsEqual(atPath: a.url.path, andPath: b.url.path)
        let matches = byteIdentical && a.sheets.count == b.sheets.count
            ? a.sheets.indices.map { SheetMatch.pair(a: $0, b: $0, byLabel: false) }
            : SheetMatcher.match(a.sheets.map(\.descriptor), b.sheets.map(\.descriptor))
        let entries = try ReportAnalysis.analyze(a: a, b: b, matches: matches, ignoreText: options.ignorePDFText)
        let content = ReportContent(entries: entries, options: options)
        guard content.hasPages else { throw CompareError.noReportContent }
        let logo = settings.loadLogo()
        return try SafeExport.write(in: selection.folder) { output in
            let count = try PDFReport(output: output, selection: selection, logo: logo, geometryReview: options.ignorePDFText)
                .write(a: a, b: b, entries: entries, content: content)
            guard PDFDocument(url: output)?.pageCount == count else { throw CompareError.report }
        }
    }
}
