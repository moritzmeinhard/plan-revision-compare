import CoreGraphics
import CoreText
import Foundation
import PlanEngine

final class PDFReport {
    private static let width: CGFloat = 842
    private static let height: CGFloat = 595
    private static let margin: CGFloat = 26
    private static let contentWidth = width - 2 * margin
    private static let footerTop: CGFloat = 550
    private static let overviewRowHeight: CGFloat = 29
    private static let gutter: CGFloat = 16
    private static let planTop: CGFloat = 24
    private static let planBottom: CGFloat = 571
    private static let stripWidth: CGFloat = 135
    private static let stripX = margin
    private static let planX = stripX + stripWidth + 10
    private static let planWidth = width - margin - planX
    private let ink = CGColor(gray: 0.095, alpha: 1)
    private let muted = CGColor(gray: 0.34, alpha: 1)
    private let linkInk = CGColor(red: 0.11, green: 0.27, blue: 0.43, alpha: 1)
    private let rule = CGColor(gray: 0.70, alpha: 1)
    private let white = CGColor(gray: 1, alpha: 1)
    private let selection: PlanSelection
    private let logo: CGImage?
    private let pdf: CGContext
    private var pageNumber = 0
    private var totalPages = 0
    private let geometryReview: Bool
    private let brandingLine: String
    var markup: MarkupCopy?
    private var hasOverview = false
    private var omittedSheets = ""
    private var labels: [String] { selection.labels }

    init(output: URL, selection: PlanSelection, logo: CGImage?, geometryReview: Bool = false,
         brandingLine: String = "") throws {
        self.geometryReview = geometryReview
        self.brandingLine = brandingLine
        self.selection = selection
        self.logo = logo
        var bounds = CGRect(x: 0, y: 0, width: Self.width, height: Self.height)
        let metadata = [kCGPDFContextTitle as String: "Plan Comparison",
                        kCGPDFContextCreator as String: "Plan Revision Compare"]
        guard let pdf = CGContext(output as CFURL, mediaBox: &bounds, metadata as CFDictionary) else {
            throw CompareError.report
        }
        self.pdf = pdf
    }

    func write(a: PDFSource, b: PDFSource, entries: [ReportEntry], content: ReportContent,
               findingsCSV: FindingsCSV? = nil) throws -> Int {
        hasOverview = content.includesOverview
        let sourceX = Self.margin + 72
        let filenames = [selection.a, selection.b].map {
            wrapped($0.lastPathComponent, size: 9.5, width: Self.contentWidth - 72)
        }
        let tableTop = 90 + CGFloat(filenames.reduce(0) { $0 + $1.count }) * 12
        let rowsPerPage = max(1, Int((535 - tableTop) / Self.overviewRowHeight))
        let overviewPageCount = hasOverview ? (entries.count + rowsPerPage - 1) / rowsPerPage : 0
        var nextPage = overviewPageCount + 1
        let firstPages: [Int?] = content.sheets.map { pages in
            guard !pages.isEmpty else { return nil }
            defer { nextPage += pages.count }
            return nextPage
        }
        totalPages = nextPage - 1
        if hasOverview {
            let priorities = entries.map(overviewPriority)
            let order = OverviewPriority.rowOrder(priorities)
            let summary = OverviewPriority.summary(priorities)
            for start in stride(from: 0, to: entries.count, by: rowsPerPage) {
                overview(entries, rows: start..<min(start + rowsPerPage, entries.count),
                         order: order, summary: summary,
                         pageNumbers: firstPages, content: content, filenames: filenames,
                         sourceX: sourceX, tableTop: tableTop)
            }
        } else {
            omittedSheets = omittedNotice(entries: entries, content: content)
        }
        for (index, pages) in content.sheets.enumerated() {
            let entry = entries[index]
            switch entry.status {
            case let .compared(registration, regions):
                guard !pages.isEmpty || ((findingsCSV != nil || markup != nil) && !regions.isEmpty) else { continue }
                try comparison(entry, a: a, b: b, registration: registration,
                               regions: regions, pages: pages, index: index, findingsCSV: findingsCSV)
            default:
                markup?.skip(entry.name)
                if !pages.isEmpty { try diagnostic(entry, a: a, b: b, destination: section(index)) }
            }
        }
        pdf.closePDF()
        return totalPages
    }

    private func section(_ index: Int) -> String { "sheet-\(index + 1)" }

    private func overview(_ entries: [ReportEntry], rows: Range<Int>, order: [Int], summary: String,
                          pageNumbers: [Int?], content: ReportContent,
                          filenames: [[CTLine]], sourceX: CGFloat, tableTop: CGFloat) {
        let subtitle: String
        if rows.count == entries.count {
            subtitle = entries.count == 1 ? "1 Sheet" : "\(entries.count) Sheets"
        } else {
            subtitle = "Sheets \(rows.lowerBound + 1)–\(rows.upperBound) of \(entries.count)"
        }
        begin("Overview", subtitle: subtitle + "  ·  " + summary, destination: rows.lowerBound == 0 ? "overview" : nil)
        let x = Self.margin
        var sourceTop: CGFloat = 69
        for (index, filename) in filenames.enumerated() {
            text(labels[index], x: x, top: sourceTop, size: 9.5, bold: true)
            draw(filename, x: sourceX, top: sourceTop, size: 9.5, leading: 12)
            sourceTop += CGFloat(filename.count) * 12 + 3
        }

        let comparisonX: CGFloat = 326
        let findingsX: CGFloat = 627
        let pageX: CGFloat = 758
        line(y: tableTop - 15)
        text("Sheet", x: x, top: tableTop - 12, size: 8.5, bold: true)
        text("Comparison", x: comparisonX, top: tableTop - 12, size: 8.5, bold: true)
        text("Findings", x: findingsX, top: tableTop - 12, size: 8.5, bold: true)
        text("Report", x: pageX, top: tableTop - 12, size: 8.5, bold: true, width: 58, right: true)
        line(y: tableTop)
        for (offset, i) in order[rows].enumerated() {
            let item = entries[i]
            let top = tableTop + CGFloat(offset) * Self.overviewRowHeight
            pdf.addDestination(overviewRow(i) as CFString, at: CGPoint(x: 0, y: Self.height - top + 20))
            let sheet = wrapped(item.name, size: 9.5, width: comparisonX - x - 15)
            draw(Array(sheet.prefix(2)), x: x, top: top + 5, size: 9.5, leading: 11)
            text(status(item), x: comparisonX, top: top + 4, size: 9.5, bold: true, width: 284)
            text(overviewEvidence(item), x: comparisonX, top: top + 16, size: 8, color: muted, width: 284)
            let pages = content.sheets[i]
            let hasFindings = pages.contains { page in
                if case .excerpts = page { return true }
                return page.hasMap
            }
            text(hasFindings ? regionLabel(item) : "—", x: findingsX, top: top + 5, size: 8.5, width: 116)
            if let page = pageNumbers[i] {
                text("p. \(page) ›", x: pageX, top: top + 5, size: 8.5, width: 58, right: true)
                pdf.setDestination(section(i) as CFString, for: rect(x, top, Self.contentWidth, Self.overviewRowHeight))
            } else {
                text("—", x: pageX, top: top + 5, size: 8.5, width: 58, right: true)
            }
            line(y: top + Self.overviewRowHeight)
        }
        end()
    }

    private func overviewPriority(_ entry: ReportEntry) -> OverviewPriority {
        switch entry.status {
        case .unaligned, .ambiguous: return .notCompared
        case .onlyA, .onlyB: return .changed
        case let .compared(registration, regions):
            if registration.partialOverlap || entry.scan { return .limitedCoverage }
            return regions.isEmpty ? .noVisibleDifferences : .changed
        }
    }

    private func overviewEvidence(_ entry: ReportEntry) -> String {
        switch entry.status {
        case .unaligned, .ambiguous: return "Not compared"
        case .onlyA, .onlyB: return "No counterpart to compare"
        case let .compared(registration, _):
            if registration.partialOverlap {
                let coverage = registration.manual ? "Manual alignment · overlap only" : "Only the overlapping area was compared"
                let extra = entry.review.evidence.first ?? (entry.scan ? "Verify scan against original" : nil)
                return extra.map { coverage + " · " + $0 } ?? coverage
            }
            let note = evidence(entry)
            return note.isEmpty ? "Full sheet compared" : note
        }
    }

    private func status(_ entry: ReportEntry) -> String {
        switch entry.status {
        case let .compared(_, regions):
            if regions.isEmpty && entry.review == .geometry { return "No visible geometry differences" }
            if regions.isEmpty { return entry.scan ? "No apparent differences in scan" : "No visible differences" }
            let noun = regions.count == 1 ? "finding" : "findings"
            return entry.scan
                ? (regions.count == 1 ? "1 possible finding" : "\(regions.count) possible findings")
                : "\(regions.count) \(noun)"
        case .unaligned: return "Alignment uncertain"
        case .onlyA: return selection.hasChronology ? "Removed" : "Only in File A"
        case .onlyB: return selection.hasChronology ? "Added" : "Only in File B"
        case .ambiguous: return "Sheet match uncertain"
        }
    }

    private func evidence(_ entry: ReportEntry, hatched: Bool = false) -> String {
        guard case let .compared(registration, _) = entry.status else { return "" }
        var terms = entry.review.evidence
        if registration.manual { terms.insert("Manual alignment · verify points", at: 0) }
        if registration.partialOverlap {
            terms.append(hatched ? "Hatching: area excluded from comparison" : "Only the overlapping area was compared")
        }
        if !registration.manual && !registration.pose.approximatelyIdentity() { terms.append("Sheets aligned") }
        if entry.scan { terms.append("Verify scan against original") }
        return terms.joined(separator: " · ")
    }

    private func omittedNotice(entries: [ReportEntry], content: ReportContent) -> String {
        var counts = [0, 0, 0, 0]
        for (entry, pages) in zip(entries, content.sheets) where pages.isEmpty {
            switch entry.status {
            case .onlyA: counts[0] += 1
            case .onlyB: counts[1] += 1
            case .unaligned: counts[2] += 1
            case .ambiguous: counts[3] += 1
            case .compared: break
            }
        }
        let states = [selection.hasChronology ? "removed" : "only in File A",
                      selection.hasChronology ? "added" : "only in File B",
                      "with uncertain alignment", "with uncertain matches"]
        let items = zip(counts, states).compactMap { count, state in count > 0 ? "\(count) \(state)" : nil }
        return items.isEmpty ? "" : "Other sheets: " + items.joined(separator: " · ")
    }

    private func regionLabel(_ entry: ReportEntry) -> String {
        guard case let .compared(_, regions) = entry.status, let first = regions.first else { return "—" }
        if regions.count <= 4 { return regions.map(\.code).joined(separator: ", ") }
        return "\(first.code)–\(regions[regions.count - 1].code)"
    }

    private func comparison(_ entry: ReportEntry, a: PDFSource, b: PDFSource,
                            registration: Registration, regions: [NumberedRegion],
                            pages: [ReportContent.SheetPage], index: Int, findingsCSV: FindingsCSV?) throws {
        if pages == [.fullSheets] && ((findingsCSV == nil && markup == nil) || regions.isEmpty) {
            try originalPages("Full Sheets", entry: entry, a: a, b: b, destination: section(index))
            return
        }
        guard let sa = entry.a, let sb = entry.b else { throw CompareError.report }
        let rawA = try a.render(sa.index, longEdge: ReportAnalysis.resolution)
        let rawB = try b.render(sb.index, longEdge: ReportAnalysis.resolution)
        let hasMap = pages.contains(where: \.hasMap)
        let hasExcerpts = pages.contains { page in
            if case .excerpts = page { return true }
            return false
        }
        var comparisonA = rawA, comparisonB = rawB
        if entry.review == .geometry {
            guard let ga = a.geometry(sa.index, matching: rawA), let gb = b.geometry(sb.index, matching: rawB)
            else { throw CompareError.report }
            comparisonA = ga
            comparisonB = gb
        }
        let map = hasMap || hasExcerpts || ((findingsCSV != nil || markup != nil) && !regions.isEmpty)
            ? ChangeMap.detect(a: comparisonA.normalized(scan: sa.scan), b: comparisonB.normalized(scan: sb.scan),
                               registration: registration, scan: entry.scan)
            : nil
        let marking = map.map { ReportMarking($0, scan: entry.scan) }
        if let marking, findingsCSV != nil || markup != nil {
            for region in regions {
                let categories = marking.findings(in: region.pixels)
                findingsCSV?.append(sheet: entry.name, finding: region.code, categories: categories,
                                    chronological: selection.hasChronology)
                markup?.append(region.code, box: region.pixels, categories: categories, page: sb.index, target: rawB,
                               registration: registration, scan: entry.scan, chronological: selection.hasChronology)
            }
        }
        let originals = entry.review == .geometry ? [] : try [
            Original(page: a.reference(sa.index), plane: rawA, index: sa.index, pose: .identity),
            Original(page: b.reference(sb.index), plane: rawB, index: sb.index, pose: registration.pose)
        ]
        var images: [CGImage] = []
        if hasExcerpts && originals.isEmpty {
            let warped = comparisonB.warped(width: comparisonA.width, height: comparisonA.height,
                                             by: registration.pose, background: 255).plane
            guard let imageA = comparisonA.grayImage(), let imageB = warped.grayImage() else { throw CompareError.report }
            images = [imageA, imageB]
        }
        let mapName = "plan-\(index + 1)"
        let wholeName = pages.contains(.fullSheets) ? "whole-\(index + 1)" : nil
        let returnPage = wholeName ?? (hasOverview ? overviewRow(index) : nil)
        for (offset, page) in pages.enumerated() {
            let destination = offset == 0 ? section(index) : nil
            switch page {
            case .overlay, .differencesOnly:
                guard let map, let marking else { throw CompareError.report }
                let firstMap = page == .overlay || !pages.contains(.overlay)
                try overlay(entry, originals: originals, map: map, marking: marking, regions: regions,
                            differencesOnly: page == .differencesOnly,
                            linkExcerpts: hasExcerpts, destination: destination, mapName: firstMap ? mapName : nil)
            case let .excerpts(range):
                guard let marking else { throw CompareError.report }
                excerpts(entry, list: range.map { regions[$0] }, originals: originals, images: images,
                         marking: marking, destination: destination, mapName: hasMap ? mapName : nil,
                         returnPage: returnPage)
            case .fullSheets:
                try originalPages("Full Sheets", entry: entry, a: a, b: b, destination: destination,
                                  alternateDestination: wholeName)
            case .exception:
                throw CompareError.report
            }
        }
    }

    private struct Original {
        let page: CGPDFPage
        let size, grid: CGSize
        let pose: Pose

        init(page: CGPDFPage, plane: Plane, index: Int, pose: Pose) throws {
            self.page = page
            self.pose = pose
            size = try pageSize(page, index: index)
            grid = CGSize(width: plane.width, height: plane.height)
        }

        func draw(in pdf: CGContext, crop: CGRect, frame: CGRect) {
            let m = SheetPlacement(size: size, grid: grid, crop: crop, frame: frame,
                                   pose: pose, preserveAspect: true)
            pdf.saveGState()
            pdf.clip(to: frame)
            pdf.concatenate(CGAffineTransform(a: m.a, b: m.b, c: m.c, d: m.d, tx: m.x, ty: m.y))
            drawPage(page, size: size, within: CGRect(origin: .zero, size: size), in: pdf)
            pdf.restoreGState()
        }
    }

    private func overlay(_ entry: ReportEntry, originals: [Original], map: ChangeMap, marking: ReportMarking,
                         regions: [NumberedRegion], differencesOnly: Bool, linkExcerpts: Bool, destination: String?, mapName: String?) throws {
        let title = differencesOnly ? "Differences Only" : "Overlay"
        let legend: [(String, CGColor)]
        if regions.isEmpty {
            legend = []
        } else {
            legend = differenceKey(marking, showCommon: !differencesOnly)
        }
        let underlay = differencesOnly ? nil : originals.first
        let clips = entry.scan || originals.isEmpty ? [] : marking.inkClips(map)
        let image = try overlayImage(map, marking: marking, rasterInk: clips.isEmpty, differencesOnly: differencesOnly || underlay != nil)
        let size = CGSize(width: image.width, height: image.height)
        let standardScale = min(762 / size.width, 382 / size.height)
        let strip = min(Self.planWidth / size.width, 517 / size.height) > standardScale
        let frame: CGRect
        if strip {
            beginPlan(title, entry: entry, legend: legend, hatched: true, destination: destination)
            frame = rect(Self.planX, Self.planTop, Self.planWidth, 517)
        } else {
            begin(title, subtitle: sheetSubtitle(entry), withSources: true, destination: destination)
            for (index, item) in legend.enumerated() {
                let x = Self.margin + CGFloat(index) * 113
                swatch(item.1, in: rect(x, 82, 11, 6))
                text(item.0, x: x + 17, top: 80, size: 8.5, width: 96)
            }
            let top: CGFloat = legend.isEmpty ? 80 : 99
            frame = rect(Self.margin, top, Self.contentWidth, 526 - top)
        }
        if let mapName {
            pdf.addDestination(mapName as CFString, at: CGPoint(x: 0, y: Self.height))
        }
        let placement = fitted(size, frame)
        if let underlay {
            underlay.draw(in: pdf, crop: CGRect(origin: .zero, size: size), frame: placement)
            pdf.saveGState()
            pdf.setBlendMode(.color)
            fill(white, placement)
            pdf.setBlendMode(.normal)
            fill(CGColor(gray: 1, alpha: 0.30), placement)
            pdf.restoreGState()
            guard let changes = image.copy(maskingColorComponents: [255,255,255,255,255,255])
            else { throw CompareError.report }
            pdf.draw(changes, in: placement)
        } else {
            pdf.draw(image, in: placement)
        }
        for clip in clips {
            pdf.saveGState()
            pdf.clip(to: clip.rectangles(grid: size, frame: placement))
            fill(white, placement)
            pdf.setFillColor(ink)
            pdf.setStrokeColor(ink)
            originals[clip.side].draw(in: pdf, crop: CGRect(origin: .zero, size: size), frame: placement)
            // Screen maps black to the report ink and keeps the paper white.
            pdf.setBlendMode(.color)
            fill(white, placement)
            pdf.setBlendMode(.screen)
            fill(clip.color.color, placement)
            pdf.restoreGState()
        }
        outline(placement)
        var tags: [CGRect] = []
        for item in regions {
            let box = item.pixels.expanded(by: 10, width: image.width, height: image.height)
            let scale = placement.width / Double(image.width)
            let region = CGRect(x: placement.minX + Double(box.x0) * scale,
                                y: placement.maxY - Double(box.y1) * scale,
                                width: Double(box.width) * scale, height: Double(box.height) * scale)
            pdf.setStrokeColor(ink)
            pdf.setLineWidth(0.6)
            pdf.stroke(region)
            let tag = marker(for: region, code: item.code, in: frame, avoiding: tags)
            tags.append(tag)
            let above = tag.midY >= region.midY
            let anchorX = min(max(tag.midX, region.minX), region.maxX)
            pdf.move(to: CGPoint(x: anchorX, y: above ? region.maxY : region.minY))
            pdf.addLine(to: CGPoint(x: tag.midX, y: above ? tag.minY : tag.maxY))
            pdf.strokePath()
            fill(white, tag)
            outline(tag, tint: ink)
            let findings = marking.findings(in: item.pixels)
            for (index, category) in findings.enumerated() {
                let height = (tag.height - 4) / CGFloat(findings.count)
                let y = tag.maxY - 2 - CGFloat(index + 1) * height
                swatch(category.color, in: CGRect(x: tag.minX + 1.5, y: y, width: 3, height: height))
            }
            text(item.code, x: tag.minX + 6, top: Self.height - tag.maxY + 2.5, size: 8)
            if linkExcerpts {
                pdf.setDestination(item.code as CFString, for: tag)
                if mapName != nil {
                    let location = region.union(tag)
                    let anchor = CGPoint(x: max(0, location.minX - 30),
                                         y: min(Self.height - 1, location.maxY + 36))
                    pdf.addDestination(markDestination(item.code) as CFString, at: anchor)
                }
            }
        }
        if strip {
            endPlan()
        } else {
            text(evidence(entry, hatched: true), x: Self.margin, top: 534, size: 8.5,
                 color: muted, width: Self.contentWidth)
            end(link: overviewLink)
        }
    }

    private func markDestination(_ code: String) -> String { "mark-\(code)" }
    private func overviewRow(_ index: Int) -> String { "overview-row-\(index + 1)" }

    private func differenceKey(_ marking: ReportMarking, showCommon: Bool) -> [(String, CGColor)] {
        let categories: [ReportInk] = [.nextOnly, .previousOnly, .changed]
        let present = categories.filter { marking.pixels.contains($0) }
        let displayed = showCommon ? present + [.shared] : present
        return displayed.map { ($0.title(chronological: selection.hasChronology), $0.color) }
    }

    private func swatch(_ color: CGColor, in area: CGRect) {
        fill(color, area)
        pdf.setStrokeColor(ink)
        pdf.setLineWidth(0.35)
        pdf.stroke(area)
    }

    private func marker(for region: CGRect, code: String, in frame: CGRect,
                        avoiding occupied: [CGRect]) -> CGRect {
        let width: CGFloat = max(25, CGFloat(code.count) * 5 + 9)
        let height: CGFloat = 15
        func tag(x: CGFloat, y: CGFloat) -> CGRect {
            CGRect(x: min(max(x, frame.minX), frame.maxX - width),
                   y: min(max(y, frame.minY), frame.maxY - height), width: width, height: height)
        }
        let x = region.midX - width / 2
        let up = region.maxY + 3
        let down = region.minY - height - 3
        let preferred = tag(x: x, y: up)
        for row in 0...10 {
            let distance = CGFloat(row) * (height + 4)
            for column in [0.0, -1, 1, -2, 2] {
                let left = x + column * (width + 4)
                for y in [up + distance, down - distance] {
                    let candidate = tag(x: left, y: y)
                    if !occupied.contains(where: { $0.insetBy(dx: -3, dy: -3).intersects(candidate) }) {
                        return candidate
                    }
                }
            }
        }
        for y in stride(from: frame.maxY - height, through: frame.minY, by: -(height + 4)) {
            for x in stride(from: frame.minX, through: frame.maxX - width, by: width + 4) {
                let candidate = tag(x: x, y: y)
                if !occupied.contains(where: { $0.insetBy(dx: -3, dy: -3).intersects(candidate) }) {
                    return candidate
                }
            }
        }
        return preferred
    }

    private func overlayImage(_ map: ChangeMap, marking: ReportMarking, rasterInk: Bool,
                              differencesOnly: Bool) throws -> CGImage {
        let w = marking.width, h = marking.height
        let palette = ReportInk.allCases.map(\.rgb)
        var pixels = [UInt8](repeating: 255, count: w * h * 3)
        for i in marking.pixels.indices {
            let category = marking.pixels[i]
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
                    shade = differencesOnly ? 255 : 255 - UInt8(Int(map.strength[i]) * 70 / 100)
                }
                pixels[offset] = shade
                pixels[offset + 1] = shade
                pixels[offset + 2] = shade
            }
        }
        guard let provider = CGDataProvider(data: Data(pixels) as CFData),
              let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 24,
                                  bytesPerRow: w * 3, space: ReportInk.colorSpace, bitmapInfo: [],
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { throw CompareError.report }
        return image
    }

    private func excerpts(_ entry: ReportEntry, list: [NumberedRegion], originals: [Original], images: [CGImage],
                          marking: ReportMarking, destination: String?, mapName: String?,
                          returnPage: String?) {
        let title = list.first?.nativeText?.titleBlock == true ? "Detail Views · Title Block" : "Detail Views"
        begin(title, subtitle: sheetSubtitle(entry), destination: destination)
        let codeX = Self.margin
        let firstX = codeX + 53
        let paneWidth = (Self.contentWidth - 53 - Self.gutter) / 2
        let secondX = firstX + paneWidth + Self.gutter
        text("No.", x: codeX, top: 69, size: 8.5, bold: true)
        sourceCaption(0, x: firstX, top: 69, width: paneWidth)
        sourceCaption(1, x: secondX, top: 69, width: paneWidth)
        line(y: 83)
        for (offset, item) in list.enumerated() {
            let top = 84 + CGFloat(offset) * 219
            pdf.addDestination(item.code as CFString, at: CGPoint(x: codeX, y: Self.height - top))
            if let target = mapName != nil ? markDestination(item.code) : returnPage {
                text(item.code, x: codeX, top: top + 11, size: 10, bold: true, color: linkInk)
                pdf.setStrokeColor(linkInk)
                pdf.setLineWidth(0.55)
                pdf.move(to: CGPoint(x: codeX, y: Self.height - top - 23))
                pdf.addLine(to: CGPoint(x: codeX + 21, y: Self.height - top - 23))
                pdf.strokePath()
                pdf.setDestination(target as CFString, for: rect(codeX - 2, top + 7, 42, 18))
            } else {
                text(item.code, x: codeX, top: top + 11, size: 10)
            }
            let box = item.pixels
            for (index, category) in marking.findings(in: box).enumerated() {
                let labelTop = top + 28 + CGFloat(index) * 11
                swatch(category.color, in: rect(codeX, labelTop + 1, 5, 5))
                text(category.title(chronological: selection.hasChronology),
                     x: codeX + 8, top: labelTop, size: 7.3, width: 44)
            }
            let hasText = item.nativeText != nil
            if let native = item.nativeText {
                for (value, x) in [(native.a, firstX), (native.b, secondX)] {
                    text("PDF text: " + value, x: x, top: top + 10, size: 8.5, width: paneWidth)
                }
            }
            let paneHeight: CGFloat = hasText ? 181 : 196
            let crop = box.excerpt(inWidth: marking.width, height: marking.height, paneAspect: paneWidth / paneHeight)
            let source = CGRect(x: crop.x0, y: crop.y0, width: crop.width, height: crop.height)
            for (side, x) in [firstX, secondX].enumerated() {
                let frame = rect(x, top + (hasText ? 25 : 10), paneWidth, paneHeight)
                let fittedRect = fitted(source.size, frame)
                if !originals.isEmpty {
                    originals[side].draw(in: pdf, crop: source, frame: fittedRect)
                } else if let snippet = images[side].cropping(to: source) {
                    pdf.draw(snippet, in: fittedRect)
                }
                outline(fittedRect)
                let scale = fittedRect.width / source.width
                let marked = CGRect(x: fittedRect.minX + Double(box.x0 - crop.x0) * scale,
                                    y: fittedRect.maxY - Double(box.y1 - crop.y0) * scale,
                                    width: Double(box.width) * scale, height: Double(box.height) * scale)
                pdf.setStrokeColor(muted)
                pdf.setLineWidth(0.6)
                pdf.setLineDash(phase: 0, lengths: [3, 2])
                pdf.stroke(marked.insetBy(dx: -2, dy: -2))
                pdf.setLineDash(phase: 0, lengths: [])
            }
            line(y: top + 218)
        }
        text(evidence(entry), x: Self.margin, top: 534, size: 8.5, color: muted, width: Self.contentWidth)
        let mapLink = (mapName ?? returnPage).map { PageLink(title: "‹ Plan View", destination: $0) }
        end(link: overviewLink ?? mapLink)
    }

    private func diagnostic(_ entry: ReportEntry, a: PDFSource, b: PDFSource, destination: String) throws {
        let detail: String?
        if case let .ambiguous(candidates) = entry.status {
            let other = entry.a == nil ? labels[0] : labels[1]
            detail = "Possible matches (\(other)): " + candidates.joined(separator: ", ")
        } else {
            detail = nil
        }
        try originalPages(status(entry), entry: entry, a: a, b: b, notice: detail, destination: destination)
    }

    private func originalPages(_ title: String, entry: ReportEntry, a: PDFSource, b: PDFSource,
                               notice: String? = nil, destination: String? = nil,
                               alternateDestination: String? = nil) throws {
        let shelves = try [(entry.a, a), (entry.b, b)].map { sheet, source -> (CGPDFPage, CGSize)? in
            guard let sheet else { return nil }
            let reference = try source.reference(sheet.index)
            return (reference, try pageSize(reference, index: sheet.index))
        }
        let sizes = shelves.compactMap { $0?.1 }
        let paired = sizes.count == 2
        let stripPane = paired ? (Self.planWidth - Self.gutter) / 2 : Self.planWidth
        let fullPane = paired ? (Self.contentWidth - Self.gutter) / 2 : Self.contentWidth
        let notes = notice.map { wrapped($0, size: 9, width: Self.contentWidth) } ?? []
        let fullTop: CGFloat = notes.isEmpty ? 81 : 85 + CGFloat(min(notes.count, 3)) * 12
        let fullHeight = 534 - fullTop - 18
        func scale(for width: CGFloat, height: CGFloat) -> CGFloat {
            sizes.map { min(width / $0.width, height / $0.height) }.min() ?? 1
        }
        let strip = scale(for: stripPane, height: 494) >= scale(for: fullPane, height: fullHeight)
        if strip {
            beginPlan(title, entry: entry, notice: notice, destination: destination)
        } else {
            let subtitle = title == status(entry) ? entry.name : sheetSubtitle(entry)
            begin(title, subtitle: subtitle, withSources: true, destination: destination)
            draw(Array(notes.prefix(3)), x: Self.margin, top: 79, size: 9, leading: 12)
        }

        if let alternateDestination {
            pdf.addDestination(alternateDestination as CFString, at: CGPoint(x: 0, y: Self.height))
        }
        let width = strip ? stripPane : fullPane
        let height: CGFloat = strip ? 494 : fullHeight
        let labelTop: CGFloat = strip ? 26 : fullTop
        let frameTop: CGFloat = strip ? 45 : fullTop + 17
        let commonScale = scale(for: width, height: height)
        for (i, shelf) in shelves.enumerated() {
            guard let (reference, size) = shelf else { continue }
            let x = (strip ? Self.planX : Self.margin) + (paired ? CGFloat(i) * (width + Self.gutter) : 0)
            let frame = rect(x, frameTop, width, height)
            let sheet = i == 0 ? entry.a : entry.b
            let label = sheet.map { "\(labels[i])   /   \($0.name)" } ?? labels[i]
            text(label, x: x, top: labelTop, size: 9, bold: true, width: width)
            let imageWidth = size.width * commonScale
            let imageHeight = size.height * commonScale
            let paper = CGRect(x: frame.midX - imageWidth / 2, y: frame.midY - imageHeight / 2,
                               width: imageWidth, height: imageHeight)
            drawPage(reference, size: size, within: paper, in: pdf)
            outline(paper)
        }
        if strip {
            endPlan()
        } else {
            text(evidence(entry), x: Self.margin, top: 534, size: 8.5, color: muted, width: Self.contentWidth)
            end(link: overviewLink)
        }
    }

    private func beginPlan(_ title: String, entry: ReportEntry, notice: String? = nil,
                           legend: [(String, CGColor)] = [], hatched: Bool = false, destination: String? = nil) {
        beginPage(destination: destination)
        let x = Self.stripX + 8
        let width = Self.stripWidth - 16
        outline(rect(Self.stripX, Self.planTop, Self.stripWidth, Self.planBottom - Self.planTop), tint: ink)
        var top: CGFloat = 33
        noticeText(status(entry), at: x, top: &top, width: width, bold: true)
        let support = evidence(entry, hatched: hatched)
        if !support.isEmpty { noticeText(support, at: x, top: &top, width: width) }
        if let notice {
            let note = wrapped(notice, size: 8.5, width: width)
            draw(Array(note.prefix(9)), x: x, top: top, size: 8.5, leading: 11)
            top += CGFloat(min(note.count, 9)) * 11 + 4
            if note.count > 9 { noticeText("More candidates in the drawing set", at: x, top: &top, width: width) }
        }
        if !legend.isEmpty {
            stripRule(top + 1)
            top += 8
            text("Legend", x: x, top: top, size: 8.5, bold: true)
            top += 15
            for (label, sample) in legend {
                swatch(sample, in: rect(x, top + 2, 11, 6))
                text(label, x: x + 17, top: top, size: 8.5, width: width - 17)
                top += 13
            }
        }
        stripRule(top + 2)
        top += 9
        text("Source Files", x: x, top: top, size: 8.5, bold: true)
        top += 16
        for (i, file) in [selection.a, selection.b].enumerated() {
            let sheet = i == 0 ? entry.a : entry.b
            text(labels[i] + (sheet.map { "   /   p. \($0.index + 1)" } ?? "   /   no sheet"),
                 x: x, top: top, size: 8.5, bold: true, width: width)
            top += 11
            let lines = wrapped(file.lastPathComponent, size: 8, width: width)
            if lines.count > 3 {
                text(file.lastPathComponent, x: x, top: top, size: 8, color: muted,
                     width: width, truncation: .middle)
                top += 11
            } else {
                draw(lines, x: x, top: top, size: 8, leading: 10)
                top += CGFloat(lines.count) * 10
            }
            top += 8
        }
        if let logo {
            stripRule(426)
            drawLogo(logo, in: rect(x, 431, width, 27), right: false)
        }
        stripRule(464)
        text("Sheet", x: x, top: 470, size: 8, bold: true)
        let id = wrapped(entry.name, size: 8.5, width: width)
        draw(Array(id.prefix(3)), x: x, top: 482, size: 8.5, leading: 9)
        stripRule(512)
        text("View", x: x, top: 518, size: 8, bold: true)
        text(title == status(entry) ? "Sheet Image" : title, x: x, top: 530, size: 9.5, bold: true, width: width)
        stripRule(548)
        text("Page \(pageNumber) / \(totalPages)", x: x, top: 555, size: 9, width: width)
    }

    private func noticeText(_ string: String, at x: CGFloat, top: inout CGFloat, width: CGFloat,
                            bold: Bool = false) {
        let lines = wrapped(string, size: 8.5, width: width, bold: bold)
        draw(lines, x: x, top: top, size: 8.5, leading: 11)
        top += CGFloat(lines.count) * 11 + 4
    }

    private func stripRule(_ top: CGFloat) {
        fill(ink, rect(Self.stripX, top, Self.stripWidth, 0.4))
    }

    private struct PageLink {
        let title: String
        let destination: String
    }

    private var overviewLink: PageLink? {
        hasOverview ? PageLink(title: "‹ Overview", destination: "overview") : nil
    }

    private func endPlan() {
        fill(rule, rect(Self.planX, Self.footerTop, Self.planWidth, 0.43))
        closeFooter(x: Self.planX, right: Self.width - Self.margin, link: overviewLink)
        pdf.endPDFPage()
    }

    private func begin(_ title: String, subtitle: String, withSources: Bool = false, destination: String? = nil) {
        beginPage(destination: destination)
        text(title, x: Self.margin, top: 22, size: 16, bold: true, width: 665)
        text(subtitle, x: Self.margin, top: 43, size: 9, color: muted, width: 675)
        if let logo {
            drawLogo(logo, in: rect(Self.width - Self.margin - 88, 23, 88, 29), right: true)
        }
        if withSources {
            let pane = (Self.contentWidth - Self.gutter) / 2
            sourceCaption(0, x: Self.margin, top: 58, width: pane)
            sourceCaption(1, x: Self.margin + pane + Self.gutter, top: 58, width: pane)
        }
        line(y: withSources ? 72 : 58)
    }

    private func sheetSubtitle(_ entry: ReportEntry) -> String {
        "\(entry.name)   /   \(status(entry))"
    }

    private func sourceCaption(_ index: Int, x: CGFloat, top: CGFloat, width: CGFloat) {
        let file = index == 0 ? selection.a : selection.b
        text("\(labels[index]): \(file.lastPathComponent)", x: x, top: top, size: 8.5,
             width: width, truncation: .middle)
    }

    private func beginPage(destination: String?) {
        pageNumber += 1
        pdf.beginPDFPage(nil)
        fill(white, rect(0, 0, Self.width, Self.height))
        if let destination {
            pdf.addDestination(destination as CFString, at: CGPoint(x: 0, y: Self.height))
        }
    }

    private func drawLogo(_ logo: CGImage, in slot: CGRect, right: Bool) {
        let fittedLogo = fitted(CGSize(width: logo.width, height: logo.height), slot)
        let aligned = fittedLogo.offsetBy(dx: right ? slot.maxX - fittedLogo.maxX : slot.minX - fittedLogo.minX,
                                         dy: 0)
        pdf.draw(logo, in: aligned)
    }

    private func end(link: PageLink? = nil) {
        line(y: Self.footerTop)
        closeFooter(x: Self.margin, right: 702, link: link)
        text("Page \(pageNumber) / \(totalPages)", x: 703, top: 558, size: 8.5,
             width: 113, right: true)
        pdf.endPDFPage()
    }

    private func closeFooter(x: CGFloat, right: CGFloat, link: PageLink?) {
        if geometryReview { text(TextReview.warning, x: x, top: 584, size: 7.5) }
        var noteX = x
        if let link {
            text(link.title, x: x, top: 558, size: 8.5, bold: true)
            pdf.setDestination(link.destination as CFString, for: rect(x - 2, 554, 80, 16))
            noteX += 86
        }
        let notices = pageNumber == 1 && !omittedSheets.isEmpty
            ? wrapped(omittedSheets, size: 8.5, width: right - noteX - 7) : []
        draw(notices, x: noteX, top: 558, size: 8.5, leading: 11)
        if notices.count < 2 && !brandingLine.isEmpty {
            text(brandingLine, x: x, top: 573, size: 8, color: muted, width: right - x - 7)
        }
    }

    private func rect(_ x: CGFloat, _ top: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
        CGRect(x: x, y: Self.height - top - height, width: width, height: height)
    }

    private func fitted(_ size: CGSize, _ frame: CGRect) -> CGRect {
        let scale = min(frame.width / size.width, frame.height / size.height)
        let width = size.width * scale, height = size.height * scale
        return CGRect(x: frame.midX - width / 2, y: frame.midY - height / 2, width: width, height: height)
    }

    private func fill(_ color: CGColor, _ box: CGRect) {
        pdf.setFillColor(color)
        pdf.fill(box)
    }

    private func outline(_ frame: CGRect, tint: CGColor? = nil) {
        pdf.setStrokeColor(tint ?? rule)
        pdf.setLineWidth(0.4)
        pdf.stroke(frame)
    }

    private func line(y: CGFloat) {
        fill(rule, rect(Self.margin, y, Self.contentWidth, 0.43))
    }

    private func font(_ size: CGFloat, bold: Bool = false) -> CTFont {
        let name = bold ? "Arial-BoldMT" : "ArialMT"
        let arial = CTFontCreateWithName(name as CFString, size, nil)
        if CTFontCopyPostScriptName(arial) as String == name { return arial }
        return CTFontCreateWithName((bold ? "Helvetica-Bold" : "Helvetica") as CFString, size, nil)
    }

    private func wrapped(_ string: String, size: CGFloat, width: CGFloat, bold: Bool = false) -> [CTLine] {
        let attributed = NSAttributedString(string: string, attributes: attributes(font(size, bold: bold), ink))
        let setter = CTTypesetterCreateWithAttributedString(attributed)
        var lines: [CTLine] = []
        var index = 0
        while index < attributed.length {
            let count = max(1, CTTypesetterSuggestLineBreak(setter, index, width))
            lines.append(CTTypesetterCreateLine(setter, CFRange(location: index, length: count)))
            index += count
        }
        return lines
    }

    private func draw(_ lines: [CTLine], x: CGFloat, top: CGFloat, size: CGFloat, leading: CGFloat) {
        let ascent = CTFontGetAscent(font(size))
        for (index, line) in lines.enumerated() {
            draw(line, x: x, baseline: Self.height - top - CGFloat(index) * leading - ascent)
        }
    }

    private func attributes(_ font: CTFont, _ color: CGColor) -> [NSAttributedString.Key: Any] {
        [.init(kCTFontAttributeName as String): font, .init(kCTForegroundColorAttributeName as String): color]
    }

    private func text(_ string: String, x: CGFloat, top: CGFloat, size: CGFloat, bold: Bool = false,
                      color: CGColor? = nil, width: CGFloat? = nil, right: Bool = false,
                      truncation: CTLineTruncationType = .end) {
        let font = font(size, bold: bold)
        let styling = attributes(font, color ?? ink)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: styling))
        let visible: CTLine
        if let width, CTLineGetTypographicBounds(line, nil, nil, nil) > width {
            let ellipsis = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: styling))
            guard let truncated = CTLineCreateTruncatedLine(line, width, truncation, ellipsis) else { return }
            visible = truncated
        } else {
            visible = line
        }
        let inset = right ? max(0, (width ?? 0) - CTLineGetTypographicBounds(visible, nil, nil, nil)) : 0
        draw(visible, x: x + inset, baseline: Self.height - top - CTFontGetAscent(font))
    }

    private func draw(_ line: CTLine, x: CGFloat, baseline: CGFloat) {
        pdf.textMatrix = .identity
        pdf.textPosition = CGPoint(x: x, y: baseline)
        CTLineDraw(line, pdf)
    }
}
