struct ReportContent {
    enum SheetPage: Equatable {
        case overlay, excerpts(Range<Int>), differencesOnly, fullSheets, exception

        var hasMap: Bool { self == .overlay || self == .differencesOnly }
    }

    let includesOverview: Bool
    let sheets: [[SheetPage]]
    var hasPages: Bool { includesOverview || sheets.contains { !$0.isEmpty } }

    init(entries: [ReportEntry], options: ReportOptions) {
        includesOverview = options.overview
        sheets = entries.map { entry in
            guard case let .compared(_, regions) = entry.status else {
                return options.exceptionSheets ? [.exception] : []
            }
            let showSheet = !regions.isEmpty || options.includeUnchanged
            var pages: [SheetPage] = []
            if options.overlay && showSheet { pages.append(.overlay) }
            if options.excerpts {
                for start in stride(from: 0, to: regions.count, by: 2) {
                    pages.append(.excerpts(start..<min(start + 2, regions.count)))
                }
            }
            if options.differencesOnly && !regions.isEmpty { pages.append(.differencesOnly) }
            if options.fullSheets && showSheet { pages.append(.fullSheets) }
            return pages
        }
    }
}
