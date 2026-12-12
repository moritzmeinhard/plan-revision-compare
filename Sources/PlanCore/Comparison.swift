import Foundation
import PDFKit
import PlanEngine

public enum PlanComparison {
    public static func run(paths: [String], options: ReportOptions? = nil,
                           settings: ReportSettingsStore = .current) throws -> URL {
        try FolderComparison.run(paths: paths) { selection in
            try compare(selection, options: options, settings: settings)
        }
    }

    private static func compare(_ selection: PlanSelection, options: ReportOptions?,
                                settings: ReportSettingsStore) throws -> URL {
        let options = try options ?? settings.loadOptions()
        guard options.hasViews else { throw CompareError.noReportViews }
        let a = try PDFSource(selection.a).indexed()
        let b = try PDFSource(selection.b).indexed()
        let byteIdentical = FileManager.default.contentsEqual(atPath: a.url.path, andPath: b.url.path)
        let matches = byteIdentical && a.sheets.count == b.sheets.count
            ? a.sheets.indices.map { SheetMatch.pair(a: $0, b: $0, byLabel: false) }
            : SheetMatcher.match(a.sheets.map(\.descriptor), b.sheets.map(\.descriptor))
        let entries = try ReportAnalysis.analyze(a: a, b: b, matches: matches, ignoreText: options.ignorePDFText,
                                                      includeTextReadouts: options.excerpts)
        let content = ReportContent(entries: entries, options: options)
        guard content.hasPages else { throw CompareError.noReportContent }
        let logo = settings.loadLogo()
        let findingsCSV = options.exportFindingsCSV ? FindingsCSV() : nil
        let markup = options.exportMarkupCopy ? MarkupCopy() : nil
        let report = try SafeExport.write(in: selection.folder) { output in
            let renderer = try PDFReport(output: output, selection: selection, logo: logo, geometryReview: options.ignorePDFText,
                                         brandingLine: options.reportBrandingLine)
            renderer.markup = markup
            let count = try renderer.write(a: a, b: b, entries: entries, content: content, findingsCSV: findingsCSV)
            guard PDFDocument(url: output)?.pageCount == count else { throw CompareError.report }
        }
        _ = try findingsCSV?.write(beside: report)
        try markup?.write(selection.b, beside: report, chronological: selection.hasChronology, available: PDFSource.geometryRuntime)
        return report
    }
}
