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

    public static func preview(paths: [String], start: Int) throws -> AlignmentPreview {
        let selection = try PlanSelection(paths: paths)
        let a = try PDFSource(selection.a).indexed(), b = try PDFSource(selection.b).indexed()
        let matches = SheetMatcher.match(a.sheets.map(\.descriptor), b.sheets.map(\.descriptor))
        return try ManualAlignment.preview(selection: selection, matches: matches, start: start,
            render: { i, j, edge in (try a.render(i, longEdge: edge), try b.render(j, longEdge: edge)) },
            scan: { (a.sheets[$0].scan, b.sheets[$1].scan) },
            proposals: { VisionRegistration.proposals(a: $0, b: $1) })
    }

    public static func repair(paths: [String], token: String, points: [Double]) throws -> URL {
        try compare(PlanSelection(paths: paths), options: nil, settings: .current,
                    repair: ManualAlignment(token: token, points: points))
    }

    private static func compare(_ selection: PlanSelection, options: ReportOptions?,
                                settings: ReportSettingsStore, repair: ManualAlignment? = nil) throws -> URL {
        let options = try options ?? settings.loadOptions()
        guard options.hasViews else { throw CompareError.noReportViews }
        let (first, second) = try InputCheck.pair(selection)
        let a = try PDFSource(selection.a).indexed()
        let b = try PDFSource(selection.b).indexed()
        let byteIdentical = FileManager.default.contentsEqual(atPath: a.url.path, andPath: b.url.path)
        let matches = byteIdentical && a.sheets.count == b.sheets.count
            ? a.sheets.indices.map { SheetMatch.pair(a: $0, b: $0, byLabel: false) }
            : SheetMatcher.match(a.sheets.map(\.descriptor), b.sheets.map(\.descriptor))
        let selected = try repair?.selected(matches) ?? matches
        let entries = try ReportAnalysis.analyze(a: a, b: b, matches: selected, ignoreText: options.ignorePDFText,
                                                 includeTextReadouts: options.excerpts, selection: selection, repair: repair)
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
            try first.verify(selection.a)
            try second.verify(selection.b)
        }
        _ = try findingsCSV?.write(beside: report)
        try markup?.write(selection.b, expected: second, beside: report, chronological: selection.hasChronology, available: PDFSource.geometryRuntime)
        return report
    }
}
