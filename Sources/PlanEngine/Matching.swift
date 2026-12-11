import Foundation

public struct Fingerprint {
    private static let side = 32
    private let density: [Double]

    public init(_ plane: Plane, scan: Bool) {
        let side = Self.side
        guard let bounds = plane.bounds(above: scan ? 58 : 40),
              bounds.width >= 12, bounds.height >= 12 else {
            density = [Double](repeating: 0, count: side * side)
            return
        }
        var grid = [Double](repeating: 0, count: side * side)
        for y in bounds.y0..<bounds.y1 {
            let row = (y - bounds.y0) * side / bounds.height
            for x in bounds.x0..<bounds.x1 {
                let ink = plane.pixels[y * plane.width + x]
                if ink > 45 {
                    let column = (x - bounds.x0) * side / bounds.width
                    grid[row * side + column] += Double(ink) / 255
                }
            }
        }
        density = grid.indices.map { index in
            let x = index % side, y = index / side
            var mass = grid[index] * 4
            if x > 0 { mass += grid[index - 1] }
            if x + 1 < side { mass += grid[index + 1] }
            if y > 0 { mass += grid[index - side] }
            if y + 1 < side { mass += grid[index + side] }
            return sqrt(mass)
        }
    }

    public func similarity(to other: Fingerprint) -> Double {
        let side = Self.side
        let denominator = sqrt(density.reduce(0) { $0 + $1 * $1 }
                               * other.density.reduce(0) { $0 + $1 * $1 })
        guard denominator > 0 else { return 0 }
        var products = [Double](repeating: 0, count: 4)
        for y in 0..<side {
            for x in 0..<side {
                let value = density[y * side + x]
                products[0] += value * other.density[y * side + x]
                products[1] += value * other.density[x * side + side - 1 - y]
                products[2] += value * other.density[(side - 1 - y) * side + side - 1 - x]
                products[3] += value * other.density[(side - 1 - x) * side + y]
            }
        }
        return (products.max() ?? 0) / denominator
    }
}

public struct SheetDescriptor {
    public let label: String?
    public let fingerprint: Fingerprint

    public init(label: String?, fingerprint: Fingerprint) {
        self.label = label
        self.fingerprint = fingerprint
    }
}

public enum SheetMatch {
    case pair(a: Int, b: Int, byLabel: Bool)
    case onlyA(Int)
    case onlyB(Int)
    case ambiguousA(Int, [Int])
    case ambiguousB(Int, [Int])
}

public enum SheetMatcher {
    public static func match(_ a: [SheetDescriptor], _ b: [SheetDescriptor]) -> [SheetMatch] {
        let labelsA = Dictionary(grouping: a.indices.compactMap { i in a[i].label.map { ($0, i) } }, by: \.0)
        let labelsB = Dictionary(grouping: b.indices.compactMap { i in b[i].label.map { ($0, i) } }, by: \.0)
        var mapping: [Int: (other: Int, byLabel: Bool)] = [:]
        var usedB: Set<Int> = []
        for (label, items) in labelsA where items.count == 1 {
            guard let matches = labelsB[label], matches.count == 1 else { continue }
            mapping[items[0].1] = (matches[0].1, true)
            usedB.insert(matches[0].1)
        }

        let remainingA = a.indices.filter { mapping[$0] == nil }
        let remainingB = b.indices.filter { !usedB.contains($0) }
        var fromA: [Int: [(other: Int, score: Double)]] = [:]
        var fromB: [Int: [(other: Int, score: Double)]] = [:]
        for i in remainingA {
            for j in remainingB {
                if let labelA = a[i].label, let labelB = b[j].label, labelA != labelB { continue }
                let score = a[i].fingerprint.similarity(to: b[j].fingerprint)
                let sharedLabel = a[i].label != nil && a[i].label == b[j].label
                guard sharedLabel || score >= 0.57 else { continue }
                fromA[i, default: []].append((j, score))
                fromB[j, default: []].append((i, score))
            }
        }
        fromA = fromA.mapValues { $0.sorted { $0.score > $1.score } }
        fromB = fromB.mapValues { $0.sorted { $0.score > $1.score } }
        func clear(_ candidates: [(other: Int, score: Double)]) -> Int? {
            guard let best = candidates.first, best.score >= 0.69 else { return nil }
            if candidates.count > 1, best.score - candidates[1].score < 0.07 { return nil }
            return best.other
        }
        for i in remainingA {
            guard let j = clear(fromA[i] ?? []), clear(fromB[j] ?? []) == i else { continue }
            mapping[i] = (j, false)
            usedB.insert(j)
        }
        return a.indices.map { i in
            if let match = mapping[i] { return .pair(a: i, b: match.other, byLabel: match.byLabel) }
            if let candidates = fromA[i], !candidates.isEmpty { return .ambiguousA(i, candidates.map(\.other)) }
            return .onlyA(i)
        } + b.indices.filter { !usedB.contains($0) }.map { j in
            if let candidates = fromB[j], !candidates.isEmpty { return .ambiguousB(j, candidates.map(\.other)) }
            return .onlyB(j)
        }
    }
}
