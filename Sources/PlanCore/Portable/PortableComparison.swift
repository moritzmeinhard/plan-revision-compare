import Foundation
import PlanEngine
import PDFiumBridge

public enum PortableComparison {
    public static func run(_ paths: [String]) throws -> URL {
        try FolderComparison.run(paths: paths) { try compare($0) }
    }

    public static func preview(paths: [String], start: Int) throws -> AlignmentPreview {
        let selection = try PlanSelection(paths: paths)
        _ = try initialize()
        let a = try PortablePDF(selection.a), b = try PortablePDF(selection.b)
        let x = try a.index(), y = try b.index()
        return try ManualAlignment.preview(selection: selection,
            matches: SheetMatcher.match(x.map(\.descriptor), y.map(\.descriptor)), start: start,
            render: { i, j, edge in (try a.render(i, edge: edge), try b.render(j, edge: edge)) },
            scan: { (x[$0].scan, y[$1].scan) }, proposals: { _, _ in [] })
    }

    public static func repair(paths: [String], token: String, points: [Double]) throws -> URL {
        try compare(PlanSelection(paths: paths), repair: ManualAlignment(token: token, points: points))
    }

    private static func compare(_ selection: PlanSelection, repair: ManualAlignment? = nil) throws -> URL {
        let fm = FileManager.default
        let inputs = try InputCheck.pair(selection)
        let (options, settingsURL) = try initialize()
        let a = try PortablePDF(selection.a), b = try PortablePDF(selection.b)
        let x = try a.index(), y = try b.index()
        let identical = x.count == y.count && fm.contentsEqual(atPath: selection.a.path, andPath: selection.b.path)
        let matches = identical ? x.indices.map { SheetMatch.pair(a: $0, b: $0, byLabel: false) }
            : SheetMatcher.match(x.map(\.descriptor), y.map(\.descriptor))
        let selected = try repair?.selected(matches) ?? matches
        return try export(selection, inputs: inputs, a: a, b: b, x: x, y: y, matches: selected, options: options,
                          settingsURL: settingsURL, repair: repair)
    }

    private static func initialize() throws -> (ReportOptions, URL?) {
        let fm = FileManager.default
        let env = ProcessInfo.processInfo.environment
        #if os(Windows)
        let runtime = "pdfium.dll"
        let settingsRoot = env["LOCALAPPDATA"].map { URL(fileURLWithPath: $0, isDirectory: true) }
        #else
        let runtime = "libpdfium.so"
        let settingsRoot: URL? = URL(fileURLWithPath: env["XDG_CONFIG_HOME"] ?? fm.homeDirectoryForCurrentUser.path + "/.config",
                               isDirectory: true)
        #endif
        let settingsURL = env["PLAN_COMPARE_EN_SETTINGS_DIRECTORY"].map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? settingsRoot?.appendingPathComponent("Plan Revision Compare EN", isDirectory: true)
        let options = try settingsURL.map { try ReportSettingsStore(directory: $0).loadOptions() } ?? .init()
        guard options.hasViews else { throw CompareError.noReportViews }
        // On installed Windows builds, load only the shipped dependency next to the worker.
        #if os(Windows)
        let library = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent(runtime)
        #else
        let library = env["PLAN_COMPARE_EN_PDFIUM_LIBRARY"].map { URL(fileURLWithPath: $0) }
            ?? URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent(runtime)
        #endif
        guard library.withUnsafeFileSystemRepresentation({ $0.map { prc_init($0) } ?? 0 }) != 0
        else { throw CompareError.pdfLibrary }
        return (options, settingsURL)
    }

    private static func export(_ selection: PlanSelection, inputs: (InputCheck, InputCheck),
                               a: PortablePDF, b: PortablePDF,
                               x: [PortableSheet], y: [PortableSheet], matches: [SheetMatch],
                               options: ReportOptions, settingsURL: URL?, repair: ManualAlignment?) throws -> URL {
        let fm = FileManager.default
        let temporary = selection.folder.appendingPathComponent(".Plan Comparison-\(UUID().uuidString).tmp")
        try Data().write(to: temporary, options: .withoutOverwriting)
        defer { try? fm.removeItem(at: temporary) }
        let findingsCSV = options.exportFindingsCSV ? FindingsCSV() : nil
        let markup = options.exportMarkupCopy ? MarkupCopy() : nil
        let count = try write(url: temporary, selection: selection, options: options, a: a, b: b, x: x, y: y,
                              matches: matches, logo: PortableLogo(settingsURL), findingsCSV: findingsCSV,
                              markup: markup, repair: repair)
        try PortablePDF.validateReport(temporary, pageCount: count)
        try inputs.0.verify(selection.a)
        try inputs.1.verify(selection.b)
        let report = try OutputPublisher.publish(temporary, stem: "Plan Comparison", ext: "pdf")
        _ = try findingsCSV?.write(beside: report)
        try markup?.write(selection.b, expected: inputs.1, beside: report, chronological: selection.hasChronology, available: true)
        return report
    }

    private static func write(url: URL, selection: PlanSelection, options: ReportOptions,
                              a: PortablePDF, b: PortablePDF, x: [PortableSheet], y: [PortableSheet],
                              matches: [SheetMatch], logo: PortableLogo?, findingsCSV: FindingsCSV?, markup: MarkupCopy?,
                              repair: ManualAlignment?) throws -> Int {
        let report = try PortableReport(url, selection: selection, options: options,
                                        sheetCount: matches.count, logo: logo, forms: PlanForms(a, b))
        report.markup = markup
        var nextFinding = 1
        for match in matches {
            switch match {
            case let .pair(i, j, _):
                let pa = x[i], pb = y[j]
                let lhs = try a.render(i), rhs = try b.render(j)
                let scan = pa.scan || pb.scan
                var comparisonA = lhs, comparisonB = rhs
                var review: TextReview = options.ignorePDFText ? .full : .off
                if options.ignorePDFText, !scan, let filteredA = a.geometry(i), let filteredB = b.geometry(j) {
                    comparisonA = filteredA
                    comparisonB = filteredB
                    review = .geometry
                }
                let inkA = comparisonA.normalized(scan: pa.scan), inkB = comparisonB.normalized(scan: pb.scan)
                let identical = comparisonA.width == comparisonB.width && comparisonA.height == comparisonB.height
                    && comparisonA.pixels == comparisonB.pixels
                let anchorsA = review == .geometry ? lhs.normalized(scan: false) : inkA
                let anchorsB = review == .geometry ? rhs.normalized(scan: false) : inkB
                var registration = identical ? Registration.identity
                    : RegistrationSearch.register(anchorsA, anchorsB, scan: scan, proposals: { [] })
                if let repair {
                    registration = try repair.apply(selection, i: i, j: j, a: lhs, b: rhs, automatic: registration)
                }
                guard let registration else {
                    try report.addException(.init(a: pa, b: pb, status: .unaligned)) { [lhs, rhs] }
                    continue
                }
                let changes = ChangeMap.detect(a: inkA, b: inkB, registration: registration, scan: scan)
                let numbers = nextFinding..<(nextFinding + changes.regions.count)
                nextFinding = numbers.upperBound
                let sheet = PortableReport.Sheet(a: pa, b: pb, status: .compared(registration, numbers), review: review)
                let readouts: [Int: FindingText]
                if options.excerpts, !options.ignorePDFText, !scan, !changes.regions.isEmpty, changes.regions.count <= 512,
                   !registration.partialOverlap, registration.pose.approximatelyIdentity() {
                    readouts = NativePageText.changes(a: a.nativeText(i, matching: lhs),
                        b: b.nativeText(j, matching: rhs), registration: registration, regions: changes.regions)
                } else { readouts = [:] }
                try report.addComparison(sheet, lhs: comparisonA, rhs: comparisonB, changes: changes,
                                         originals: [lhs, rhs], findingsCSV: findingsCSV, textReadouts: readouts)
            case let .onlyA(i):
                try report.addException(.init(a: x[i], b: nil, status: .onlyA)) { [try a.render(i), nil] }
            case let .onlyB(j):
                try report.addException(.init(a: nil, b: y[j], status: .onlyB)) { [nil, try b.render(j)] }
            case let .ambiguousA(i, candidates):
                let status = PortableReport.Sheet.Status.ambiguous(candidates.map { y[$0].name })
                try report.addException(.init(a: x[i], b: nil, status: status)) { [try a.render(i), nil] }
            case let .ambiguousB(j, candidates):
                let status = PortableReport.Sheet.Status.ambiguous(candidates.map { x[$0].name })
                try report.addException(.init(a: nil, b: y[j], status: status)) { [nil, try b.render(j)] }
            }
        }
        return try report.finish()
    }
}
