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

    var name: String {
        if let a, let b { return "\(a.name) ↔ \(b.name)" }
        return a?.name ?? b?.name ?? ""
    }

    var scan: Bool { a?.scan == true || b?.scan == true }
}

struct NumberedRegion {
    let code: String
    let pixels: PixelBox
}

enum ReportAnalysis {
    static let resolution = 2304

    static func analyze(a: PDFSource, b: PDFSource, matches: [SheetMatch]) throws -> [ReportEntry] {
        var next = 1
        return try matches.map { match in
            switch match {
            case let .pair(i, j, byLabel):
                let sa = a.sheets[i], sb = b.sheets[j]
                let rawA = try a.render(i, longEdge: resolution)
                let rawB = try b.render(j, longEdge: resolution)
                let inkA = rawA.normalized(scan: sa.scan), inkB = rawB.normalized(scan: sb.scan)
                let scan = sa.scan || sb.scan
                let equal = rawA.width == rawB.width && rawA.height == rawB.height && rawA.pixels == rawB.pixels
                let registration = equal ? .identity : RegistrationSearch.register(inkA, inkB, scan: scan) {
                    VisionRegistration.proposals(a: inkA, b: inkB)
                }
                guard let registration else {
                    return ReportEntry(a: sa, b: sb, byLabel: byLabel, status: .unaligned)
                }
                let changes = equal ? [] : ChangeMap.detect(a: inkA, b: inkB, registration: registration, scan: scan).regions
                let numbers = changes.map { bounds in
                    let code = String(format: "F%02d", next)
                    next += 1
                    return NumberedRegion(code: code, pixels: bounds)
                }
                return ReportEntry(a: sa, b: sb, byLabel: byLabel, status: .compared(registration, numbers))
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
