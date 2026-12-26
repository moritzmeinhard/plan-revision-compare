import Foundation
import PlanEngine

/// Streams each rendered sheet to a landscape A4 report. Only page metadata
/// stays in memory so the overview and links can be completed after analysis.
final class PortableReport {
    struct Sheet {
        enum Status {
            case compared(Registration, Range<Int>)
            case unaligned, onlyA, onlyB, ambiguous([String])
        }

        let a: PortableSheet?
        let b: PortableSheet?
        let status: Status
        var review: TextReview = .off
        var sources: [PortableSheet?] { [a, b] }
        var scan: Bool { a?.scan == true || b?.scan == true }
        var name: String {
            if let a, let b { return "\(a.name) ↔ \(b.name)" }
            return a?.name ?? b?.name ?? ""
        }
    }

    private struct Row {
        let sheet: Sheet
        let firstPage: Int?
        let findings: Range<Int>
    }

    private struct Finding {
        let number: Int
        let pixels: PixelBox
        let nativeText: FindingText?
        var code: String { PortableReport.findingCode(number) }
    }

    private static let width: CGFloat = 842
    private static let height: CGFloat = 595
    private static let margin: CGFloat = 26
    private static let contentWidth = width - 2 * margin
    private static let footerTop: CGFloat = 550
    private static let rowHeight: CGFloat = 29
    private static let gutter: CGFloat = 16
    private static let planTop: CGFloat = 24
    private static let stripWidth: CGFloat = 135
    private static let planX = margin + stripWidth + 10
    private static let planWidth = width - margin - planX

    private enum Destination: Hashable {
        case overview, overviewRow(Int), sheet(Int), map(Int), whole(Int), mark(Int), excerpt(Int)
    }

    private struct Position {
        let page: Int
        let x, top: CGFloat
    }

    private struct Link {
        let rect: CGRect
        let target: Destination
    }

    private struct FooterLink {
        let title: String
        let target: Destination
    }

    private struct Page {
        let id, content: Int
        let images: [Int]
        let links: [Link]
        let rail: Bool
        let footerLink: FooterLink?
    }

    var markup: MarkupCopy?
    private let file: FileHandle
    private let forms: PlanForms
    private let spoolURL: URL
    private let spool: FileHandle
    private var streams: [(id: Int, size: Int, attributes: String)] = []
    private var base = 0
    private var writing = false
    private let options: ReportOptions
    private let chronological: Bool
    private let labels: [String]
    private let filenames: [String]
    private let sourceLines: [[String]]
    private let sheetCount, rowsPerPage, overviewCount: Int
    private let tableTop: CGFloat
    private var offset = 0
    private var xref = [0, 0, 0, 0, 0, 0] // free entry, catalog, page tree, and three fonts
    private var pages: [Page] = []
    private var rows: [Row] = []
    private var destinations: [Destination: Position] = [:]
    private var logoID: Int?
    private var logo: PortableLogo?

    private var nextPage: Int { overviewCount + pages.count + 1 }
    private var overviewLink: FooterLink? {
        options.overview ? FooterLink(title: "‹ Overview", target: .overview) : nil
    }

    init(_ url: URL, selection: PlanSelection, options: ReportOptions, sheetCount: Int,
         logo: PortableLogo?, forms: PlanForms) throws {
        self.forms = forms
        file = try FileHandle(forWritingTo: url)
        let scratch = url.appendingPathExtension("streams")
        spoolURL = scratch
        try Data().write(to: scratch, options: .withoutOverwriting)
        do {
            spool = try FileHandle(forUpdating: scratch)
        } catch {
            try? FileManager.default.removeItem(at: scratch)
            throw error
        }
        self.options = options
        self.sheetCount = sheetCount
        chronological = selection.hasChronology
        labels = selection.labels
        filenames = [selection.a.lastPathComponent, selection.b.lastPathComponent]
        sourceLines = filenames.map { PDFText.wrapped($0, size: 9.5, width: Self.contentWidth - 72) }
        tableTop = 90 + CGFloat(sourceLines.reduce(0) { $0 + $1.count }) * 12
        rowsPerPage = max(1, Int((535 - tableTop) / Self.rowHeight))
        overviewCount = options.overview ? (sheetCount + rowsPerPage - 1) / rowsPerPage : 0

        if let logo {
            self.logo = logo
            logoID = try imageStream(logo.bytes, width: logo.width, height: logo.height,
                                     rgb: !logo.gray, filter: "DCTDecode")
        }
    }

    deinit {
        try? file.close()
        try? spool.close()
        try? FileManager.default.removeItem(at: spoolURL)
    }

    func addComparison(_ sheet: Sheet, lhs: Plane, rhs: Plane, changes: ChangeMap, originals: [Plane?],
                       findingsCSV: FindingsCSV? = nil, textReadouts: [Int: FindingText] = [:]) throws {
        guard case let .compared(registration, numbers) = sheet.status else { throw CompareError.report }
        let showSheet = !numbers.isEmpty || options.includeUnchanged
        let overlay = options.overlay && showSheet
        let excerpts = options.excerpts && !numbers.isEmpty
        let differences = options.differencesOnly && !numbers.isEmpty
        let whole = options.fullSheets && showSheet
        let hasMap = overlay || differences
        let index = rows.count
        let firstPage = nextPage
        rows.append(Row(sheet: sheet,
                        firstPage: hasMap || excerpts || whole ? firstPage : nil,
                        findings: hasMap || excerpts ? numbers : numbers.lowerBound..<numbers.lowerBound))
        let findings = zip(numbers, changes.regions).enumerated().map {
            Finding(number: $0.element.0, pixels: $0.element.1, nativeText: textReadouts[$0.offset])
        }
        let marking = hasMap || excerpts || ((findingsCSV != nil || markup != nil) && !findings.isEmpty)
            ? ReportMarking(changes, scan: sheet.scan) : nil
        if let marking, let target = sheet.b, findingsCSV != nil || markup != nil {
            for finding in findings {
                let categories = marking.findings(in: finding.pixels)
                findingsCSV?.append(sheet: sheet.name, finding: finding.code, categories: categories, chronological: chronological)
                markup?.append(finding.code, box: finding.pixels, categories: categories, page: target.index, target: rhs,
                               registration: registration, scan: sheet.scan, chronological: chronological)
            }
        }

        if overlay, let marking {
            try addMap(sheet, rightGrid: CGSize(width: rhs.width, height: rhs.height), changes: changes, marking: marking, findings: findings,
                       differencesOnly: false, linkExcerpts: excerpts, preferred: true, index: index)
        }
        if excerpts, let marking {
            let aligned = rhs.warped(width: lhs.width, height: lhs.height, by: registration.pose, background: 255).plane
            let images = [Image(gray: lhs), Image(gray: aligned)]
            for group in FindingText.detailGroups(findings.map { $0.nativeText?.titleBlock == true }) {
                try addExcerpts(sheet, findings: group.map { findings[$0] },
                                images: images, rightGrid: CGSize(width: rhs.width, height: rhs.height), marking: marking, hasMap: hasMap, whole: whole, index: index)
            }
        }
        if differences, let marking {
            try addMap(sheet, rightGrid: CGSize(width: rhs.width, height: rhs.height), changes: changes, marking: marking, findings: findings,
                       differencesOnly: true, linkExcerpts: excerpts, preferred: !overlay, index: index)
        }
        if whole {
            // The whole-sheet view also serves as a linked plan when neither map is selected.
            let linkedFindings = excerpts && !hasMap ? findings : []
            try addOriginals("Full Sheets", sheet: sheet, planes: originals, index: index,
                             findings: linkedFindings, marking: marking, isWhole: true)
        }
    }

    func addException(_ sheet: Sheet, planes: () throws -> [Plane?]) throws {
        markup?.skip(sheet.name)
        let index = rows.count
        rows.append(Row(sheet: sheet, firstPage: options.exceptionSheets ? nextPage : nil, findings: 0..<0))
        guard options.exceptionSheets else { return }
        let notice: String?
        if case let .ambiguous(candidates) = sheet.status {
            let other = sheet.a == nil ? labels[0] : labels[1]
            notice = "Possible matches (\(other)): " + candidates.joined(separator: ", ")
        } else {
            notice = nil
        }
        try addOriginals(status(sheet), sheet: sheet, planes: planes(), index: index, notice: notice)
    }

    private func overviewPriority(_ sheet: Sheet) -> OverviewPriority {
        switch sheet.status {
        case .unaligned, .ambiguous: return .notCompared
        case .onlyA, .onlyB: return .changed
        case let .compared(registration, numbers):
            if registration.partialOverlap || sheet.scan { return .limitedCoverage }
            return numbers.isEmpty ? .noVisibleDifferences : .changed
        }
    }

    private func overviewEvidence(_ sheet: Sheet) -> String {
        switch sheet.status {
        case .unaligned, .ambiguous: return "Not compared"
        case .onlyA, .onlyB: return "No counterpart to compare"
        case let .compared(registration, _):
            if registration.partialOverlap {
                let coverage = registration.manual ? "Manual alignment · overlap only" : "Only the overlapping area was compared"
                let extra = sheet.review.evidence.first ?? (sheet.scan ? "Verify scan against original" : nil)
                return extra.map { coverage + " · " + $0 } ?? coverage
            }
            let note = evidence(sheet)
            return note.isEmpty ? "Full sheet compared" : note
        }
    }

    private func status(_ sheet: Sheet) -> String {
        switch sheet.status {
        case let .compared(_, numbers):
            if numbers.isEmpty {
                if sheet.review == .geometry { return "No visible geometry differences" }
                return sheet.scan ? "No apparent differences in scan" : "No visible differences"
            }
            if sheet.scan {
                return numbers.count == 1 ? "1 possible finding" : "\(numbers.count) possible findings"
            }
            return numbers.count == 1 ? "1 finding" : "\(numbers.count) findings"
        case .unaligned: return "Alignment uncertain"
        case .onlyA: return chronological ? "Removed" : "Only in File A"
        case .onlyB: return chronological ? "Added" : "Only in File B"
        case .ambiguous: return "Sheet match uncertain"
        }
    }

    private func evidence(_ sheet: Sheet, hatched: Bool = false) -> String {
        guard case let .compared(registration, _) = sheet.status else { return "" }
        var terms = sheet.review.evidence
        if registration.manual { terms.insert("Manual alignment · verify points", at: 0) }
        if registration.partialOverlap {
            terms.append(hatched ? "Hatching: area excluded from comparison" : "Only the overlapping area was compared")
        }
        if !registration.manual && !registration.pose.approximatelyIdentity() { terms.append("Sheets aligned") }
        if sheet.scan { terms.append("Verify scan against original") }
        return terms.joined(separator: " · ")
    }

    private func omittedNotice() -> String {
        var counts = [0, 0, 0, 0]
        for row in rows where row.firstPage == nil {
            switch row.sheet.status {
            case .onlyA: counts[0] += 1
            case .onlyB: counts[1] += 1
            case .unaligned: counts[2] += 1
            case .ambiguous: counts[3] += 1
            case .compared: break
            }
        }
        let states = [chronological ? "removed" : "only in File A",
                      chronological ? "added" : "only in File B",
                      "with uncertain alignment", "with uncertain matches"]
        let items = zip(counts, states).compactMap { $0 > 0 ? "\($0) \($1)" : nil }
        return items.isEmpty ? "" : "Other sheets: " + items.joined(separator: " · ")
    }

    private func addOverview(_ range: Range<Int>, order: [Int], summary: String) throws {
        var page = newPage()
        let subtitle: String
        if range.count == rows.count {
            subtitle = rows.count == 1 ? "1 Sheet" : "\(rows.count) Sheets"
        } else {
            subtitle = "Sheets \(range.lowerBound + 1)–\(range.upperBound) of \(rows.count)"
        }
        if range.lowerBound == 0 { setDestination(.overview, on: page) }
        header("Overview", subtitle: subtitle + "  ·  " + summary, on: &page)
        var sourceTop: CGFloat = 69
        for (index, lines) in sourceLines.enumerated() {
            page.text(labels[index], x: Self.margin, top: sourceTop, size: 9.5, bold: true)
            page.lines(lines, x: Self.margin + 72, top: sourceTop, size: 9.5, leading: 12)
            sourceTop += CGFloat(lines.count) * 12 + 3
        }

        let comparisonX: CGFloat = 326
        let findingsX: CGFloat = 627
        let pageX: CGFloat = 758
        page.rule(top: tableTop - 15)
        page.text("Sheet", x: Self.margin, top: tableTop - 12, size: 8.5, bold: true)
        page.text("Comparison", x: comparisonX, top: tableTop - 12, size: 8.5, bold: true)
        page.text("Findings", x: findingsX, top: tableTop - 12, size: 8.5, bold: true)
        page.text("Report", x: pageX, top: tableTop - 12, size: 8.5, bold: true, width: 58, right: true)
        page.rule(top: tableTop)
        for (offset, i) in order[range].enumerated() {
            let row = rows[i]
            let top = tableTop + CGFloat(offset) * Self.rowHeight
            setDestination(.overviewRow(i), on: page, top: top - 20)
            let sheet = PDFText.wrapped(row.sheet.name, size: 9.5, width: comparisonX - Self.margin - 15)
            page.lines(sheet.prefix(2), x: Self.margin, top: top + 5, size: 9.5, leading: 11)
            page.text(status(row.sheet), x: comparisonX, top: top + 4, size: 9.5, bold: true, width: 284)
            page.text(overviewEvidence(row.sheet), x: comparisonX, top: top + 16, size: 8, color: .muted, width: 284)
            let codes: String
            if row.findings.count > 4 {
                codes = Self.findingCode(row.findings.lowerBound) + "–" + Self.findingCode(row.findings.upperBound - 1)
            } else {
                codes = row.findings.isEmpty ? "—" : row.findings.map(Self.findingCode).joined(separator: ", ")
            }
            page.text(codes, x: findingsX, top: top + 5, size: 8.5, width: 116)
            page.text(row.firstPage.map { "p. \($0) ›" } ?? "—", x: pageX, top: top + 5,
                      size: 8.5, width: 58, right: true)
            if row.firstPage != nil {
                page.link(Self.rect(Self.margin, top, Self.contentWidth, Self.rowHeight), to: .sheet(i))
            }
            page.rule(top: top + Self.rowHeight)
        }
        try save(page)
    }

    private typealias Legend = [(title: String, color: Color)]

    private func addMap(_ sheet: Sheet, rightGrid: CGSize, changes: ChangeMap, marking: ReportMarking, findings: [Finding],
                        differencesOnly: Bool, linkExcerpts: Bool, preferred: Bool, index: Int) throws {
        let title = differencesOnly ? "Differences Only" : "Overlay"
        let categories: [ReportInk] = [.nextOnly, .previousOnly, .changed]
        let present = categories.filter { marking.pixels.contains($0) }
        let displayed = differencesOnly ? present : present + [.shared]
        let legend: Legend = findings.isEmpty ? [] : displayed.map { ($0.title(chronological: chronological), .ink($0)) }
        let source = sheet.a
        let slot = try (differencesOnly || sheet.review == .geometry) ? nil : source.flatMap {
            try forms.slot(side: 0, index: $0.index)
        }
        let clips = sheet.scan || sheet.review == .geometry ? [] : marking.inkClips(changes)
        var layers: [(InkClip, Int, CGSize)] = []
        for clip in clips {
            guard let page = clip.side == 0 ? sheet.a : sheet.b,
                  let id = try forms.slot(side: clip.side, index: page.index) else {
                layers.removeAll()
                break
            }
            layers.append((clip, id, page.pageSize))
        }
        let image = Image(overlay: changes, marking: marking, rasterInk: layers.isEmpty, differencesOnly: differencesOnly || slot != nil)
        let standardScale = min(762 / image.size.width, 382 / image.size.height)
        let rail = min(Self.planWidth / image.size.width, 517 / image.size.height) > standardScale
        var page = sheetPage(index)
        if preferred { setDestination(.map(index), on: page) }

        let frame: CGRect
        if rail {
            planRail(title, sheet: sheet, legend: legend, hatched: true, on: &page)
            frame = Self.rect(Self.planX, Self.planTop, Self.planWidth, 517)
        } else {
            header(title, subtitle: subtitle(sheet), withSources: true, on: &page)
            for (i, item) in legend.enumerated() {
                let x = Self.margin + CGFloat(i) * 113
                page.swatch(item.color, in: Self.rect(x, 82, 11, 6))
                page.text(item.title, x: x + 17, top: 80, size: 8.5, width: 96)
            }
            let top: CGFloat = legend.isEmpty ? 80 : 99
            frame = Self.rect(Self.margin, top, Self.contentWidth, 526 - top)
            page.text(evidence(sheet, hatched: true), x: Self.margin, top: 534, size: 8.5,
                      color: .muted, width: Self.contentWidth)
        }
        let placement = Self.fitted(image.size, in: frame)
        if let source, let slot {
            page.original(slot, size: source.pageSize, grid: image.size, frame: placement, muted: true)
        }
        try draw(image, in: placement, on: &page, transparent: slot != nil)
        if case let .compared(registration, _) = sheet.status {
            for (clip, id, size) in layers {
                page.tinted(clip, slot: id, size: size, grid: image.size, rightGrid: rightGrid,
                            pose: registration.pose, frame: placement)
            }
        }
        page.stroke(placement)
        drawFindings(findings, marking: marking, picture: image, in: placement, frame: frame,
                     linkExcerpts: linkExcerpts, addDestinations: preferred, on: &page)
        try save(page, rail: rail, footerLink: overviewLink)
    }

    private func drawFindings(_ findings: [Finding], marking: ReportMarking, picture: Image,
                              in placement: CGRect, frame: CGRect, linkExcerpts: Bool,
                              addDestinations: Bool, on page: inout Canvas) {
        var tags: [CGRect] = []
        for finding in findings {
            let pixels = finding.pixels.expanded(by: 10, width: picture.width, height: picture.height)
            let region = Self.project(pixels, originX: 0, originY: 0,
                                      scale: placement.width / picture.size.width, onto: placement)
            page.stroke(region, color: .text, lineWidth: 0.6)
            let tag = Self.marker(for: region, code: finding.code, in: frame, avoiding: tags)
            tags.append(tag)
            let above = tag.midY >= region.midY
            let anchorX = min(max(tag.midX, region.minX), region.maxX)
            page.line(from: CGPoint(x: anchorX, y: above ? region.maxY : region.minY),
                      to: CGPoint(x: tag.midX, y: above ? tag.minY : tag.maxY), color: .text, width: 0.6)
            page.fill(tag, color: .white)
            page.stroke(tag, color: .text)
            let categories = marking.findings(in: finding.pixels)
            for (i, category) in categories.enumerated() {
                let height = (tag.height - 4) / CGFloat(categories.count)
                let y = tag.maxY - 2 - CGFloat(i + 1) * height
                page.swatch(.ink(category), in: CGRect(x: tag.minX + 1.5, y: y, width: 3, height: height))
            }
            page.text(finding.code, x: tag.minX + 6, top: Self.height - tag.maxY + 2.5, size: 8)
            if linkExcerpts {
                page.link(tag, to: .excerpt(finding.number))
                if addDestinations {
                    let location = region.union(tag)
                    setDestination(.mark(finding.number), on: page, x: max(0, location.minX - 30),
                                   top: max(1, Self.height - location.maxY - 36))
                }
            }
        }
    }

    private static func marker(for region: CGRect, code: String, in frame: CGRect,
                               avoiding occupied: [CGRect]) -> CGRect {
        let width = max(25, CGFloat(code.count) * 5 + 9)
        let height: CGFloat = 15
        func tag(x: CGFloat, y: CGFloat) -> CGRect {
            CGRect(x: min(max(x, frame.minX), frame.maxX - width),
                   y: min(max(y, frame.minY), frame.maxY - height), width: width, height: height)
        }
        func available(_ box: CGRect) -> Bool {
            !occupied.contains { $0.insetBy(dx: -3, dy: -3).intersects(box) }
        }
        let x = region.midX - width / 2
        let up = region.maxY + 3
        let down = region.minY - height - 3
        for row in 0...10 {
            let distance = CGFloat(row) * (height + 4)
            for column in [0.0, -1, 1, -2, 2] {
                let left = x + column * (width + 4)
                for y in [up + distance, down - distance] {
                    let candidate = tag(x: left, y: y)
                    if available(candidate) { return candidate }
                }
            }
        }
        for y in stride(from: frame.maxY - height, through: frame.minY, by: -(height + 4)) {
            for x in stride(from: frame.minX, through: frame.maxX - width, by: width + 4) {
                let candidate = tag(x: x, y: y)
                if available(candidate) { return candidate }
            }
        }
        return tag(x: x, y: up)
    }

    private func addExcerpts(_ sheet: Sheet, findings: [Finding], images: [Image], rightGrid: CGSize,
                             marking: ReportMarking, hasMap: Bool, whole: Bool, index: Int) throws {
        var page = sheetPage(index)
        let title = findings.first?.nativeText?.titleBlock == true ? "Detail Views · Title Block" : "Detail Views"
        header(title, subtitle: subtitle(sheet), on: &page)
        let codeX = Self.margin
        let firstX = codeX + 53
        let paneWidth = (Self.contentWidth - 53 - Self.gutter) / 2
        let columns = [firstX, firstX + paneWidth + Self.gutter]
        page.text("No.", x: codeX, top: 69, size: 8.5, bold: true)
        for (i, x) in columns.enumerated() { sourceCaption(i, x: x, top: 69, width: paneWidth, on: &page) }
        page.rule(top: 83)
        let fallback: Destination? = options.overview ? .overviewRow(index) : nil
        for (offset, finding) in findings.enumerated() {
            let top = 84 + CGFloat(offset) * 219
            setDestination(.excerpt(finding.number), on: page, x: codeX, top: top)
            let target: Destination? = hasMap || whole ? .mark(finding.number) : fallback
            page.text(finding.code, x: codeX, top: top + 11, size: 10,
                      bold: target != nil, color: target == nil ? .text : .link)
            if let target {
                page.fill(Self.rect(codeX, top + 22.5, 21, 0.55), color: .link)
                page.link(Self.rect(codeX - 2, top + 7, 42, 18), to: target)
            }
            for (i, category) in marking.findings(in: finding.pixels).enumerated() {
                let labelTop = top + 28 + CGFloat(i) * 11
                page.swatch(.ink(category), in: Self.rect(codeX, labelTop + 1, 5, 5))
                page.text(category.title(chronological: chronological), x: codeX + 8,
                          top: labelTop, size: 7.3, width: 44)
            }
            let box = finding.pixels
            let hasText = finding.nativeText != nil
            if let native = finding.nativeText {
                for (value, x) in zip([native.a, native.b], columns) {
                    page.text("PDF text: " + value, x: x, top: top + 10, size: 8.5, width: paneWidth)
                }
            }
            let paneHeight: CGFloat = hasText ? 181 : 196
            let crop = box.excerpt(inWidth: images[0].width, height: images[0].height, paneAspect: paneWidth / paneHeight)
            for (side, x) in columns.enumerated() {
                let image = images[side]
                let snippet = image.crop(crop)
                let placement = Self.fitted(snippet.size, in: Self.rect(x, top + (hasText ? 25 : 10), paneWidth, paneHeight))
                if sheet.review != .geometry, let source = sheet.sources[side],
                   case let .compared(registration, _) = sheet.status,
                   let slot = try forms.slot(side: side, index: source.index) {
                    page.original(slot, size: source.pageSize, grid: side == 0 ? image.size : rightGrid,
                                  frame: placement, crop: CGRect(x: crop.x0, y: crop.y0, width: crop.width, height: crop.height),
                                  pose: side == 0 ? .identity : registration.pose)
                } else {
                    try draw(snippet, in: placement, on: &page)
                }
                page.stroke(placement)
                let marked = Self.project(box, originX: crop.x0, originY: crop.y0,
                                          scale: placement.width / snippet.size.width, onto: placement)
                page.stroke(marked.insetBy(dx: -2, dy: -2), color: .muted, lineWidth: 0.6, dashed: true)
            }
            page.rule(top: top + 218)
        }
        page.text(evidence(sheet), x: Self.margin, top: 534, size: 8.5, color: .muted, width: Self.contentWidth)
        let planLink: FooterLink? = hasMap || whole
            ? FooterLink(title: "‹ Plan View", target: hasMap ? .map(index) : .whole(index)) : nil
        try save(page, footerLink: overviewLink ?? planLink)
    }

    private func addOriginals(_ title: String, sheet: Sheet, planes: [Plane?], index: Int,
                              notice: String? = nil, findings: [Finding] = [], marking: ReportMarking? = nil,
                              isWhole: Bool = false) throws {
        let sizes = sheet.sources.map { $0?.pageSize }
        let paired = sizes.compactMap { $0 }.count == 2
        let railPane = paired ? (Self.planWidth - Self.gutter) / 2 : Self.planWidth
        let fullPane = paired ? (Self.contentWidth - Self.gutter) / 2 : Self.contentWidth
        let notes = notice.map { PDFText.wrapped($0, size: 9, width: Self.contentWidth) } ?? []
        let fullTop: CGFloat = notes.isEmpty ? 81 : 85 + CGFloat(min(notes.count, 3)) * 12
        let fullHeight = 534 - fullTop - 18
        func scale(width: CGFloat, height: CGFloat) -> CGFloat {
            sizes.compactMap { $0 }.map { min(width / $0.width, height / $0.height) }.min() ?? 1
        }
        let railScale = scale(width: railPane, height: 494)
        let fullScale = scale(width: fullPane, height: fullHeight)
        let rail = railScale >= fullScale
        var page = sheetPage(index)
        if isWhole { setDestination(.whole(index), on: page) }
        if rail {
            planRail(title, sheet: sheet, notice: notice, on: &page)
        } else {
            header(title, subtitle: isWhole ? subtitle(sheet) : sheet.name, withSources: true, on: &page)
            page.lines(notes.prefix(3), x: Self.margin, top: 79, size: 9, leading: 12)
            page.text(evidence(sheet), x: Self.margin, top: 534, size: 8.5, color: .muted, width: Self.contentWidth)
        }
        let width = rail ? railPane : fullPane
        let commonScale = rail ? railScale : fullScale
        for (i, plane) in planes.enumerated() {
            guard let plane, let source = sheet.sources[i] else { continue }
            let x = (rail ? Self.planX : Self.margin) + (paired ? CGFloat(i) * (width + Self.gutter) : 0)
            let frame = Self.rect(x, rail ? 45 : fullTop + 17, width, rail ? 494 : fullHeight)
            page.text("\(labels[i])   /   \(source.name)", x: x, top: rail ? 26 : fullTop,
                      size: 9, bold: true, width: width)
            let w = source.pageSize.width * commonScale, h = source.pageSize.height * commonScale
            let paper = CGRect(x: frame.midX - w / 2, y: frame.midY - h / 2, width: w, height: h)
            let image = Image(gray: plane)
            if let slot = try forms.slot(side: i, index: source.index) {
                page.original(slot, size: source.pageSize, grid: image.size, frame: paper)
            } else {
                try draw(image, in: paper, on: &page)
            }
            page.stroke(paper)
            if i == 0, !findings.isEmpty, let marking {
                drawFindings(findings, marking: marking, picture: image, in: paper, frame: frame,
                             linkExcerpts: true, addDestinations: true, on: &page)
            }
        }
        try save(page, rail: rail, footerLink: overviewLink)
    }

    private func planRail(_ title: String, sheet: Sheet, notice: String? = nil, legend: Legend = [],
                          hatched: Bool = false, on page: inout Canvas) {
        let x = Self.margin + 8
        let width = Self.stripWidth - 16
        page.stroke(Self.rect(Self.margin, Self.planTop, Self.stripWidth, 571 - Self.planTop), color: .text)
        var top: CGFloat = 33
        func stripRule(_ y: CGFloat) { page.rule(top: y, width: Self.stripWidth, color: .text) }
        func noticeText(_ value: String, bold: Bool = false) {
            let lines = PDFText.wrapped(value, size: 8.5, width: width, bold: bold)
            page.lines(lines, x: x, top: top, size: 8.5, leading: 11, bold: bold)
            top += CGFloat(lines.count) * 11 + 4
        }
        noticeText(status(sheet), bold: true)
        let support = evidence(sheet, hatched: hatched)
        if !support.isEmpty { noticeText(support) }
        if let notice {
            let lines = PDFText.wrapped(notice, size: 8.5, width: width)
            page.lines(lines.prefix(9), x: x, top: top, size: 8.5, leading: 11)
            top += CGFloat(min(lines.count, 9)) * 11 + 4
            if lines.count > 9 { noticeText("More candidates in the drawing set") }
        }
        if !legend.isEmpty {
            stripRule(top + 1)
            top += 8
            page.text("Legend", x: x, top: top, size: 8.5, bold: true)
            top += 15
            for item in legend {
                page.swatch(item.color, in: Self.rect(x, top + 2, 11, 6))
                page.text(item.title, x: x + 17, top: top, size: 8.5, width: width - 17)
                top += 13
            }
        }
        stripRule(top + 2)
        top += 9
        page.text("Source Files", x: x, top: top, size: 8.5, bold: true)
        top += 16
        for (i, filename) in filenames.enumerated() {
            let location = sheet.sources[i].map { "p. \($0.index + 1)" } ?? "no sheet"
            page.text("\(labels[i])   /   \(location)", x: x, top: top, size: 8.5, bold: true, width: width)
            top += 11
            let lines = PDFText.wrapped(filename, size: 8, width: width)
            if lines.count > 3 {
                page.text(filename, x: x, top: top, size: 8, color: .muted, width: width, middle: true)
                top += 11
            } else {
                page.lines(lines, x: x, top: top, size: 8, leading: 10)
                top += CGFloat(lines.count) * 10
            }
            top += 8
        }
        if logoID != nil {
            stripRule(426)
            drawLogo(in: Self.rect(x, 431, width, 27), right: false, on: &page)
        }
        stripRule(464)
        page.text("Sheet", x: x, top: 470, size: 8, bold: true)
        let id = PDFText.wrapped(sheet.name, size: 8.5, width: width)
        page.lines(id.prefix(3), x: x, top: 482, size: 8.5, leading: 9)
        stripRule(512)
        page.text("View", x: x, top: 518, size: 8, bold: true)
        page.text(title == status(sheet) ? "Sheet Image" : title, x: x, top: 530, size: 9.5, bold: true, width: width)
        stripRule(548)
    }

    private func header(_ title: String, subtitle: String, withSources: Bool = false, on page: inout Canvas) {
        page.text(title, x: Self.margin, top: 22, size: 16, bold: true, width: 665)
        page.text(subtitle, x: Self.margin, top: 43, size: 9, color: .muted, width: 675)
        drawLogo(in: Self.rect(Self.width - Self.margin - 88, 23, 88, 29), right: true, on: &page)
        if withSources {
            let pane = (Self.contentWidth - Self.gutter) / 2
            sourceCaption(0, x: Self.margin, top: 58, width: pane, on: &page)
            sourceCaption(1, x: Self.margin + pane + Self.gutter, top: 58, width: pane, on: &page)
        }
        page.rule(top: withSources ? 72 : 58)
    }

    private func subtitle(_ sheet: Sheet) -> String { "\(sheet.name)   /   \(status(sheet))" }

    private func sourceCaption(_ index: Int, x: CGFloat, top: CGFloat, width: CGFloat, on page: inout Canvas) {
        page.text("\(labels[index]): \(filenames[index])", x: x, top: top, size: 8.5, width: width, middle: true)
    }

    private func drawLogo(in slot: CGRect, right: Bool, on page: inout Canvas) {
        guard let logo, let logoID else { return }
        let fitted = Self.fitted(CGSize(width: logo.width, height: logo.height), in: slot)
        let shift = right ? slot.maxX - fitted.maxX : slot.minX - fitted.minX
        page.image(logoID, in: fitted.offsetBy(dx: shift, dy: 0))
    }

    private func footer(for page: Page, number: Int, total: Int, omitted: String) -> Canvas {
        var canvas = Canvas(id: page.id)
        let x = page.rail ? Self.planX : Self.margin
        canvas.rule(top: Self.footerTop, x: x, width: page.rail ? Self.planWidth : Self.contentWidth)
        var noteX = x
        if let link = page.footerLink {
            canvas.text(link.title, x: x, top: 558, size: 8.5, bold: true)
            canvas.link(Self.rect(x - 2, 554, 80, 16), to: link.target)
            noteX += 86
        }
        let right: CGFloat = page.rail ? Self.width - Self.margin : 702
        let notices = number == 1 && !omitted.isEmpty
            ? PDFText.wrapped(omitted, size: 8.5, width: right - noteX - 7) : []
        canvas.lines(notices.prefix(3), x: noteX, top: 558, size: 8.5, leading: 11)
        if notices.count < 2 {
            canvas.text(options.reportBrandingLine, x: x, top: 573, size: 8, color: .muted, width: right - x - 7)
        }
        if options.ignorePDFText {
            canvas.text(TextReview.warning, x: x, top: 584, size: 7.5)
        }
        let pagination = "Page \(number) / \(total)"
        if page.rail {
            canvas.text(pagination, x: Self.margin + 8, top: 555, size: 9, width: Self.stripWidth - 16)
        } else {
            canvas.text(pagination, x: 703, top: 558, size: 8.5, width: 113, right: true)
        }
        return canvas
    }

    private static func findingCode(_ number: Int) -> String { String(format: "F%02d", number) }

    private static func rect(_ x: CGFloat, _ top: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
        CGRect(x: x, y: Self.height - top - height, width: width, height: height)
    }

    private static func fitted(_ size: CGSize, in frame: CGRect) -> CGRect {
        let scale = min(frame.width / size.width, frame.height / size.height)
        let width = size.width * scale, height = size.height * scale
        return CGRect(x: frame.midX - width / 2, y: frame.midY - height / 2, width: width, height: height)
    }

    private static func project(_ box: PixelBox, originX: Int, originY: Int, scale: CGFloat,
                                onto placement: CGRect) -> CGRect {
        CGRect(x: placement.minX + CGFloat(box.x0 - originX) * scale,
               y: placement.maxY - CGFloat(box.y1 - originY) * scale,
               width: CGFloat(box.width) * scale, height: CGFloat(box.height) * scale)
    }

    private func newPage() -> Canvas {
        var page = Canvas(id: allocate())
        page.fill(Self.rect(0, 0, Self.width, Self.height), color: .white)
        return page
    }

    private func sheetPage(_ index: Int) -> Canvas {
        let page = newPage()
        if destinations[.sheet(index)] == nil { setDestination(.sheet(index), on: page) }
        return page
    }

    private func setDestination(_ destination: Destination, on page: Canvas, x: CGFloat = 0, top: CGFloat = 0) {
        destinations[destination] = Position(page: page.id, x: x, top: top)
    }

    private func save(_ page: Canvas, rail: Bool = false, footerLink: FooterLink? = nil) throws {
        let content = try stream(Data(page.commands.utf8))
        pages.append(Page(id: page.id, content: content, images: page.images, links: page.links,
                          rail: rail, footerLink: footerLink))
    }

    func finish() throws -> Int {
        guard rows.count == sheetCount else { throw CompareError.report }
        let detailCount = pages.count
        if options.overview {
            let priorities = rows.map { overviewPriority($0.sheet) }
            let order = OverviewPriority.rowOrder(priorities)
            let summary = OverviewPriority.summary(priorities)
            for start in stride(from: 0, to: rows.count, by: rowsPerPage) {
                try addOverview(start..<min(start + rowsPerPage, rows.count), order: order, summary: summary)
            }
        }
        let ordered = pages.dropFirst(detailCount) + pages.prefix(detailCount)
        guard !ordered.isEmpty else { throw CompareError.noReportContent }
        // Original form references are assigned by PDFium. Relocate the
        // report's logical IDs after that prefix, streaming one object at a time.
        var prefix = try forms.prefix()
        base = prefix.offsets.count - 1
        if base == 0 { try push("%PDF-1.7\n") }
        else { try push(prefix.bytes) }
        prefix.bytes = Data()
        writing = true
        try spool.seek(toOffset: 0)
        for record in streams {
            let bytes = try spool.read(upToCount: record.size) ?? Data()
            guard bytes.count == record.size else { throw CompareError.report }
            try writeStream(record.id, bytes, record.attributes)
        }
        let info = allocate()
        try object(info, "<< /Title (Plan Comparison) /Creator (Plan Revision Compare) >>")
        try object(1, "<< /Type /Catalog /Pages \(base+2) 0 R >>")
        let kids = ordered.map { "\(base+$0.id) 0 R" }.joined(separator: " ")
        try object(2, "<< /Type /Pages /Count \(ordered.count) /Kids [\(kids)] >>")
        try object(3, "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>")
        try object(4, "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>")
        try object(5, "<< /Type /Font /Subtype /Type1 /BaseFont /Symbol >>")
        let omitted = options.overview ? "" : omittedNotice()
        for (i, page) in ordered.enumerated() {
            let footer = footer(for: page, number: i + 1, total: ordered.count, omitted: omitted)
            let footerID = try stream(Data(footer.commands.utf8))
            let annotations = try (page.links + footer.links).map { link in
                guard let target = destinations[link.target] else { throw CompareError.report }
                let rect = [link.rect.minX, link.rect.minY, link.rect.maxX, link.rect.maxY]
                    .map(Self.number).joined(separator: " ")
                let id = allocate()
                let position = "\(Self.number(target.x)) \(Self.number(Self.height - target.top))"
                try object(id, "<< /Type /Annot /Subtype /Link /Rect [\(rect)] /Border [0 0 0] /A << /S /GoTo /D [\(base+target.page) 0 R /XYZ \(position) null] >> >>")
                return "\(base+id) 0 R"
            }
            let resources = Set(page.images).sorted().map { id in
                id < 0 ? "/Plan\(-id) \(prefix.objects[-id - 1]) 0 R" : "/Im\(id) \(base+id) 0 R"
            }.joined(separator: " ")
            let links = annotations.isEmpty ? "" : " /Annots [\(annotations.joined(separator: " "))]"
            let bounds = "\(Self.number(Self.width)) \(Self.number(Self.height))"
            try object(page.id, "<< /Type /Page /Parent \(base+2) 0 R /MediaBox [0 0 \(bounds)] "
                + "/Resources << /Font << /F1 \(base+3) 0 R /F2 \(base+4) 0 R /F3 \(base+5) 0 R >> "
                + "/ExtGState << /Tint << /BM /Screen >> /Gray << /BM /Color >> /Fade << /BM /Normal /ca 0.30 >> >> /XObject << \(resources) >> >> "
                + "/Contents [\(base+page.content) 0 R \(base+footerID) 0 R]\(links) >>")
        }
        xref = prefix.offsets + xref.dropFirst()
        let start = offset
        try push("xref\n0 \(xref.count)\n0000000000 65535 f \n")
        for position in xref.dropFirst() { try push(String(format: "%010lld 00000 n \n", Int64(position))) }
        try push("trailer\n<< /Size \(xref.count) /Root \(base+1) 0 R /Info \(base+info) 0 R >>\nstartxref\n\(start)\n%%EOF\n")
        try file.synchronize()
        return ordered.count
    }

    private func push(_ data: Data) throws {
        try file.write(contentsOf: data)
        offset += data.count
    }

    private func push(_ string: String) throws { try push(Data(string.utf8)) }

    private func allocate() -> Int {
        xref.append(0)
        return xref.count - 1
    }

    private func object(_ id: Int, _ content: String) throws {
        xref[id] = offset
        try push("\(base+id) 0 obj\n\(content)\nendobj\n")
    }

    private func stream(_ data: Data, _ attributes: String = "") throws -> Int {
        let id = allocate()
        if writing {
            try writeStream(id, data, attributes)
        } else {
            try spool.write(contentsOf: data)
            streams.append((id, data.count, attributes))
        }
        return id
    }

    private func writeStream(_ id: Int, _ data: Data, _ attributes: String) throws {
        xref[id] = offset
        try push("\(base+id) 0 obj\n<< /Length \(data.count) \(attributes) >>\nstream\n")
        try push(data)
        try push("\nendstream\nendobj\n")
    }

    private func imageStream(_ bytes: Data, width: Int, height: Int, rgb: Bool, filter: String, transparent: Bool = false) throws -> Int {
        let mask = transparent ? "/Mask [255 255 255 255 255 255]" : ""
        let space = rgb ? "/DeviceRGB" : "/DeviceGray"
        return try stream(bytes, "/Type /XObject /Subtype /Image /Width \(width) /Height \(height) "
                          + "/ColorSpace \(space) /BitsPerComponent 8 /Interpolate false \(mask) /Filter /\(filter)")
    }

    private func draw(_ image: Image, in rect: CGRect, on page: inout Canvas, transparent: Bool = false) throws {
        let id = try imageStream(Self.rle(image.data), width: image.width, height: image.height,
                                 rgb: image.rgb, filter: "RunLengthDecode", transparent: transparent)
        page.image(id, in: rect)
    }

    private static func number(_ value: CGFloat) -> String {
        String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), Double(value))
    }

    private enum Color {
        case white, text, muted, rule, link, ink(ReportInk)

        var components: String {
            switch self {
            case .white: return "1"
            case .text: return "0.095"
            case .muted: return "0.34"
            case .rule: return "0.70"
            case .link: return "0.11 0.27 0.43"
            case .ink(let category):
                return category.rgb.map { number(CGFloat($0) / 255) }.joined(separator: " ")
            }
        }
        var rgb: Bool {
            switch self {
            case .link, .ink: return true
            default: return false
            }
        }
        var fill: String { components + (rgb ? " rg" : " g") }
        var stroke: String { components + (rgb ? " RG" : " G") }
    }

    private struct Canvas {
        let id: Int
        var commands = ""
        var images: [Int] = []
        var links: [Link] = []

        mutating func text(_ value: String, x: CGFloat, top: CGFloat, size: CGFloat,
                           bold: Bool = false, color: Color = .text, width: CGFloat? = nil,
                           right: Bool = false, middle: Bool = false) {
            guard !value.isEmpty else { return }
            let visible = width.map { PDFText.truncated(value, size: size, width: $0, bold: bold, middle: middle) }
                ?? value
            let inset = right ? max(0, (width ?? 0) - PDFText.width(visible, size: size, bold: bold)) : 0
            let baseline = PortableReport.height - top - size * 0.905
            commands += "\(color.fill)\nBT 1 0 0 1 \(number(x + inset)) \(number(baseline)) Tm "
            let parts = visible.split(separator: "↔", omittingEmptySubsequences: false)
            for (i, part) in parts.enumerated() {
                if i > 0 { commands += "/F3 \(number(size)) Tf <AB> Tj " }
                if !part.isEmpty {
                    commands += "/\(bold ? "F2" : "F1") \(number(size)) Tf <\(PDFText.hex(part))> Tj "
                }
            }
            commands += "ET\n"
        }

        mutating func lines(_ values: some Collection<String>, x: CGFloat, top: CGFloat, size: CGFloat,
                            leading: CGFloat, bold: Bool = false) {
            for (index, line) in values.enumerated() {
                text(line, x: x, top: top + CGFloat(index) * leading, size: size, bold: bold)
            }
        }

        private func path(_ rect: CGRect) -> String {
            [rect.minX, rect.minY, rect.width, rect.height].map(number).joined(separator: " ") + " re"
        }

        mutating func fill(_ rect: CGRect, color: Color) {
            commands += "\(color.fill) \(path(rect)) f\n"
        }

        mutating func stroke(_ rect: CGRect, color: Color = .rule, lineWidth: CGFloat = 0.4,
                             dashed: Bool = false) {
            commands += "\(color.stroke) \(number(lineWidth)) w "
            if dashed { commands += "[3 2] 0 d " }
            commands += "\(path(rect)) S"
            commands += dashed ? " [] 0 d\n" : "\n"
        }

        mutating func line(from a: CGPoint, to b: CGPoint, color: Color, width: CGFloat) {
            commands += "\(color.stroke) \(number(width)) w \(number(a.x)) \(number(a.y)) m "
                + "\(number(b.x)) \(number(b.y)) l S\n"
        }

        mutating func rule(top: CGFloat, x: CGFloat = PortableReport.margin,
                           width: CGFloat = PortableReport.contentWidth, color: Color = .rule) {
            fill(rect(x, top, width, 0.43), color: color)
        }

        mutating func swatch(_ sample: Color, in rect: CGRect) {
            fill(rect, color: sample)
            stroke(rect, color: .text, lineWidth: 0.35)
        }

        mutating func tinted(_ clip: InkClip, slot: Int, size: CGSize, grid: CGSize,
                             rightGrid: CGSize, pose: Pose, frame: CGRect) {
            commands += "q\n"
            for rect in clip.rectangles(grid: grid, frame: frame) { commands += path(rect) + "\n" }
            commands += "W n 1 g \(path(frame)) f\n"
            original(slot, size: size, grid: clip.side == 0 ? grid : rightGrid, frame: frame,
                     crop: CGRect(origin: .zero, size: grid), pose: clip.side == 0 ? .identity : pose)
            commands += "/Gray gs 1 g \(path(frame)) f /Tint gs \(Color.ink(clip.color).fill) \(path(frame)) f Q\n"
        }

        mutating func original(_ slot: Int, size: CGSize, grid: CGSize, frame: CGRect,
                               crop: CGRect? = nil, pose: Pose = .identity, muted: Bool = false) {
            let m = SheetPlacement(size: size, grid: grid, crop: crop ?? CGRect(origin: .zero, size: grid),
                                   frame: frame, pose: pose, preserveAspect: false)
            let matrix = [m.a, m.b, m.c, m.d, m.x, m.y].map {
                String(format: "%.9f", locale: Locale(identifier: "en_US_POSIX"), $0)
            }.joined(separator: " ")
            images.append(-slot)
            commands += "q \(path(frame)) W n q 0 g 0 G 1 w [] 0 d \(matrix) cm /Plan\(slot) Do Q\n"
            if muted {
                commands += "/Gray gs 1 g \(path(frame)) f /Fade gs \(path(frame)) f\n"
            }
            commands += "Q\n"
        }

        mutating func image(_ id: Int, in rect: CGRect) {
            images.append(id)
            commands += "q \(number(rect.width)) 0 0 \(number(rect.height)) "
                + "\(number(rect.minX)) \(number(rect.minY)) cm /Im\(id) Do Q\n"
        }

        mutating func link(_ rect: CGRect, to target: Destination) {
            links.append(Link(rect: rect, target: target))
        }
    }

    private struct Image {
        let width, height: Int
        let rgb: Bool
        let data: [UInt8]
        var size: CGSize { CGSize(width: width, height: height) }

        init(gray: Plane) { self.init(width: gray.width, height: gray.height, rgb: false, data: gray.pixels) }

        init(overlay: ChangeMap, marking: ReportMarking, rasterInk: Bool, differencesOnly: Bool) {
            let w = marking.width, h = marking.height
            let palette = ReportInk.allCases.map(\.rgb)
            var pixels = [UInt8](repeating: 255, count: w * h * 3)
            for (i, category) in marking.pixels.enumerated() {
                let offset = i * 3
                switch category {
                case .previousOnly, .nextOnly, .changed:
                    guard rasterInk else { continue }
                    let color = palette[Int(category.rawValue)]
                    pixels[offset] = color[0]
                    pixels[offset + 1] = color[1]
                    pixels[offset + 2] = color[2]
                case .outside, .shared:
                    let shade: UInt8
                    if category == .outside {
                        shade = (i / w + i % w).isMultiple(of: 19) ? 213 : 245
                    } else if rasterInk && marking.hasYellowNeighbor(i) {
                        shade = 57
                    } else {
                        shade = differencesOnly ? 255 : 255 - UInt8(Int(overlay.strength[i]) * 70 / 100)
                    }
                    pixels[offset] = shade
                    pixels[offset + 1] = shade
                    pixels[offset + 2] = shade
                }
            }
            self.init(width: w, height: h, rgb: true, data: pixels)
        }

        func crop(_ box: PixelBox) -> Self {
            var next: [UInt8] = []
            let channels = rgb ? 3 : 1
            next.reserveCapacity(box.width * box.height * channels)
            for y in box.y0..<box.y1 {
                next.append(contentsOf: data[((y * width + box.x0) * channels)..<((y * width + box.x1) * channels)])
            }
            return Self(width: box.width, height: box.height, rgb: rgb, data: next)
        }

        private init(width: Int, height: Int, rgb: Bool, data: [UInt8]) {
            self.width = width
            self.height = height
            self.rgb = rgb
            self.data = data
        }
    }

    private static func rle(_ data: [UInt8]) -> Data {
        var encoded = Data()
        encoded.reserveCapacity(data.count / 8)
        var i = 0
        while i < data.count {
            var length = 1
            while length < 128, i + length < data.count, data[i + length] == data[i] { length += 1 }
            if length > 2 {
                encoded.append(UInt8(257 - length))
                encoded.append(data[i])
                i += length
            } else {
                let start = i
                i += 1
                while i < data.count, i - start < 128 {
                    if i + 2 < data.count, data[i] == data[i + 1], data[i] == data[i + 2] { break }
                    i += 1
                }
                encoded.append(UInt8(i - start - 1))
                data.withUnsafeBufferPointer {
                    encoded.append($0.baseAddress!.advanced(by: start), count: i - start)
                }
            }
        }
        encoded.append(128)
        return encoded
    }

    private enum PDFText {
        // Standard PDF font advances in thousandths of an em, indexed by WinAnsi byte minus 32.
        // Match PDF viewer layout without depending on installed fonts or the process locale.
        private static let regular = [
            278, 278, 355, 556, 556, 889, 667, 191, 333, 333, 389, 584, 278, 333, 278, 278,
            556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 278, 278, 584, 584, 584, 556,
            1015, 667, 667, 722, 722, 667, 611, 778, 722, 278, 500, 667, 556, 833, 722, 778,
            667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 278, 278, 278, 469, 556,
            333, 556, 556, 500, 556, 556, 278, 556, 556, 222, 222, 500, 222, 833, 556, 556,
            556, 556, 333, 500, 278, 556, 500, 722, 500, 500, 500, 334, 260, 334, 584, 350,
            556, 350, 222, 556, 333, 1000, 556, 556, 333, 1000, 667, 333, 1000, 350, 611, 350,
            350, 222, 222, 333, 333, 350, 556, 1000, 333, 1000, 500, 333, 944, 350, 500, 667,
            278, 333, 556, 556, 556, 556, 260, 556, 333, 737, 370, 556, 584, 333, 737, 333,
            400, 584, 333, 333, 333, 556, 537, 278, 333, 333, 365, 556, 834, 834, 834, 611,
            667, 667, 667, 667, 667, 667, 1000, 722, 667, 667, 667, 667, 278, 278, 278, 278,
            722, 722, 778, 778, 778, 778, 778, 584, 778, 722, 722, 722, 722, 667, 667, 611,
            556, 556, 556, 556, 556, 556, 889, 500, 556, 556, 556, 556, 278, 278, 278, 278,
            556, 556, 556, 556, 556, 556, 556, 584, 611, 556, 556, 556, 556, 500, 556, 500,
        ]
        private static let bold = [
            278, 333, 474, 556, 556, 889, 722, 238, 333, 333, 389, 584, 278, 333, 278, 278,
            556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 333, 333, 584, 584, 584, 611,
            975, 722, 722, 722, 722, 667, 611, 778, 722, 278, 556, 722, 611, 833, 722, 778,
            667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 333, 278, 333, 584, 556,
            333, 556, 611, 556, 611, 556, 333, 611, 611, 278, 278, 556, 278, 889, 611, 611,
            611, 611, 389, 556, 333, 611, 556, 778, 556, 556, 500, 389, 280, 389, 584, 350,
            556, 350, 278, 556, 500, 1000, 556, 556, 333, 1000, 667, 333, 1000, 350, 611, 350,
            350, 278, 278, 500, 500, 350, 556, 1000, 333, 1000, 556, 333, 944, 350, 500, 667,
            278, 333, 556, 556, 556, 556, 280, 556, 333, 737, 370, 556, 584, 333, 737, 333,
            400, 584, 333, 333, 333, 611, 556, 278, 333, 333, 365, 556, 834, 834, 834, 611,
            722, 722, 722, 722, 722, 722, 1000, 722, 667, 667, 667, 667, 278, 278, 278, 278,
            722, 722, 778, 778, 778, 778, 778, 584, 778, 722, 722, 722, 722, 667, 667, 611,
            556, 556, 556, 556, 556, 556, 889, 556, 556, 556, 556, 556, 278, 278, 278, 278,
            611, 611, 611, 611, 611, 611, 611, 584, 611, 611, 611, 611, 611, 556, 611, 556,
        ]

        private static let punctuation: [UInt32: UInt8] = [
            0x20AC: 0x80, 0x201A: 0x82, 0x0192: 0x83, 0x201E: 0x84, 0x2026: 0x85, 0x2020: 0x86,
            0x2021: 0x87, 0x02C6: 0x88, 0x2030: 0x89, 0x0160: 0x8A, 0x2039: 0x8B, 0x0152: 0x8C,
            0x017D: 0x8E, 0x2018: 0x91, 0x2019: 0x92, 0x201C: 0x93, 0x201D: 0x94, 0x2022: 0x95,
            0x2013: 0x96, 0x2014: 0x97, 0x02DC: 0x98, 0x2122: 0x99, 0x0161: 0x9A, 0x203A: 0x9B,
            0x0153: 0x9C, 0x017E: 0x9E, 0x0178: 0x9F
        ]

        private static func byte(_ scalar: Unicode.Scalar) -> UInt8 {
            let value = scalar.value
            if (32...126).contains(value) || (160...255).contains(value) { return UInt8(value) }
            return punctuation[value] ?? (scalar.properties.isWhitespace ? 32 : 63)
        }

        static func hex(_ value: Substring) -> String {
            let digits = Array("0123456789ABCDEF".utf8)
            let scalars = value.precomposedStringWithCanonicalMapping.unicodeScalars
            var encoded: [UInt8] = []
            encoded.reserveCapacity(2 * scalars.count)
            for scalar in scalars {
                let code = byte(scalar)
                encoded.append(digits[Int(code >> 4)])
                encoded.append(digits[Int(code & 15)])
            }
            return String(decoding: encoded, as: UTF8.self)
        }

        static func width(_ value: String, size: CGFloat, bold: Bool) -> CGFloat {
            let widths = bold ? Self.bold : regular
            let units = value.precomposedStringWithCanonicalMapping.unicodeScalars.reduce(0) { sum, scalar in
                sum + (scalar == "↔" ? 1042 : widths[Int(byte(scalar)) - 32])
            }
            return CGFloat(units) * size / 1000
        }

        static func wrapped(_ value: String, size: CGFloat, width limit: CGFloat, bold: Bool = false) -> [String] {
            var lines: [String] = []
            var line = ""
            for word in value.split(whereSeparator: \.isWhitespace) {
                let candidate = line.isEmpty ? String(word) : line + " " + word
                if width(candidate, size: size, bold: bold) <= limit {
                    line = candidate
                    continue
                }
                if !line.isEmpty { lines.append(line) }
                line = ""
                for character in word {
                    let next = line + String(character)
                    if !line.isEmpty, width(next, size: size, bold: bold) > limit {
                        lines.append(line)
                        line = String(character)
                    } else {
                        line = next
                    }
                }
            }
            if !line.isEmpty { lines.append(line) }
            return lines
        }

        static func truncated(_ value: String, size: CGFloat, width limit: CGFloat, bold: Bool, middle: Bool) -> String {
            guard width(value, size: size, bold: bold) > limit else { return value }
            let ellipsis = "…"
            var remaining = limit - width(ellipsis, size: size, bold: bold)
            guard remaining >= 0 else { return "" }
            var left = "", right = ""
            var letters = value[...]
            var atStart = true
            while let character = atStart ? letters.first : letters.last {
                let advance = width(String(character), size: size, bold: bold)
                guard advance <= remaining else { break }
                remaining -= advance
                if atStart {
                    left.append(character)
                    letters = letters.dropFirst()
                } else {
                    right = String(character) + right
                    letters = letters.dropLast()
                }
                if middle { atStart.toggle() }
            }
            return left + ellipsis + right
        }
    }
}
