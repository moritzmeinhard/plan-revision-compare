struct ReportContent {
    enum SheetPage: Equatable {
        case overlay, excerpts([Int]), differencesOnly, fullSheets, exception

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
                let groups = FindingText.detailGroups(regions.map { $0.nativeText?.titleBlock == true })
                pages.append(contentsOf: groups.map(SheetPage.excerpts))
            }
            if options.differencesOnly && !regions.isEmpty { pages.append(.differencesOnly) }
            if options.fullSheets && showSheet { pages.append(.fullSheets) }
            return pages
        }
    }
}
