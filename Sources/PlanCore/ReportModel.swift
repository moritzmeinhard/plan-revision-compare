import Foundation
import PlanEngine

struct ReportEntry {
    enum Status {
        case compared(Registration, [NumberedRegion])
        case unaligned
        case onlyA
        case onlyB
        case ambiguous([String])
    }
    let a: SheetPage?
    let b: SheetPage?
    let byLabel: Bool
    let status: Status
    var review: TextReview = .off

    var name: String {
        if let a, let b { return "\(a.name) ↔ \(b.name)" }
        return a?.name ?? b?.name ?? ""
    }

    var scan: Bool { a?.scan == true || b?.scan == true }
}

struct NumberedRegion {
    let code: String
    let pixels: PixelBox
    var nativeText: FindingText? = nil
}

enum ReportAnalysis {
    static let resolution = 2304

    static func analyze(a: PDFSource, b: PDFSource, matches: [SheetMatch], ignoreText: Bool = false,
                        includeTextReadouts: Bool = true, selection: PlanSelection, repair: ManualAlignment?) throws -> [ReportEntry] {
        var next = 1
        return try matches.map { match in
            switch match {
            case let .pair(i, j, byLabel):
                let sa = a.sheets[i], sb = b.sheets[j]
                let originalA = try a.render(i, longEdge: resolution)
                let originalB = try b.render(j, longEdge: resolution)
                var rawA = originalA, rawB = originalB
                var review: TextReview = ignoreText ? .full : .off
                if ignoreText, !sa.scan, !sb.scan, let ga = a.geometry(i, matching: rawA),
                   let gb = b.geometry(j, matching: rawB) {
                    rawA = ga
                    rawB = gb
                    review = .geometry
                }
                let inkA = rawA.normalized(scan: sa.scan), inkB = rawB.normalized(scan: sb.scan)
                let scan = sa.scan || sb.scan
                let equal = rawA.width == rawB.width && rawA.height == rawB.height && rawA.pixels == rawB.pixels
                let anchorsA = review == .geometry ? originalA.normalized(scan: false) : inkA
                let anchorsB = review == .geometry ? originalB.normalized(scan: false) : inkB
                var registration = equal ? .identity : RegistrationSearch.register(anchorsA, anchorsB, scan: scan) {
                    VisionRegistration.proposals(a: anchorsA, b: anchorsB)
                }
                if let repair {
                    registration = try repair.apply(selection, i: i, j: j, a: originalA, b: originalB, automatic: registration)
                }
                guard let registration else {
                    return ReportEntry(a: sa, b: sb, byLabel: byLabel, status: .unaligned)
                }
                let changes = equal ? [] : ChangeMap.detect(a: inkA, b: inkB, registration: registration, scan: scan).regions
                let readouts: [Int: FindingText]
                if includeTextReadouts, !ignoreText, !scan, !changes.isEmpty, changes.count <= 512,
                   !registration.partialOverlap, registration.pose.approximatelyIdentity() {
                    readouts = NativePageText.changes(a: a.nativeText(i, matching: rawA),
                        b: b.nativeText(j, matching: rawB), registration: registration, regions: changes)
                } else { readouts = [:] }
                let numbers = changes.enumerated().map { index, bounds in
                    let code = String(format: "F%02d", next)
                    next += 1
                    return NumberedRegion(code: code, pixels: bounds, nativeText: readouts[index])
                }
                return ReportEntry(a: sa, b: sb, byLabel: byLabel, status: .compared(registration, numbers), review: review)
            case let .onlyA(i):
                return ReportEntry(a: a.sheets[i], b: nil, byLabel: false, status: .onlyA)
            case let .onlyB(j):
                return ReportEntry(a: nil, b: b.sheets[j], byLabel: false, status: .onlyB)
            case let .ambiguousA(i, candidates):
                return ReportEntry(a: a.sheets[i], b: nil, byLabel: false,
                                   status: .ambiguous(candidates.map { b.sheets[$0].name }))
            case let .ambiguousB(j, candidates):
                return ReportEntry(a: nil, b: b.sheets[j], byLabel: false,
                                   status: .ambiguous(candidates.map { a.sheets[$0].name }))
            }
        }
    }
}
