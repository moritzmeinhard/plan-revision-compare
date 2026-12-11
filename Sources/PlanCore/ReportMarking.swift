#if canImport(CoreGraphics)
import CoreGraphics
#endif
import PlanEngine

enum ReportInk: UInt8, CaseIterable {
    case shared, previousOnly, nextOnly, outside, changed

    static let findings: [Self] = [.previousOnly, .nextOnly, .changed]
#if canImport(CoreGraphics)
    static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
#endif

    var rgb: [UInt8] {
        switch self {
        case .previousOnly: return [0xEF, 0x24, 0x00]
        case .nextOnly: return [0x2E, 0xB4, 0x01]
        case .changed: return [0xFF, 0xD9, 0x00]
        case .shared: return [107, 107, 107]
        case .outside: return [245, 245, 245]
        }
    }

#if canImport(CoreGraphics)
    var color: CGColor {
        CGColor(colorSpace: Self.colorSpace, components: rgb.map { CGFloat($0) / 255 } + [1])!
    }

#endif

    func title(chronological: Bool) -> String {
        switch self {
        case .previousOnly: return chronological ? "Removed" : "File A only"
        case .nextOnly: return chronological ? "Added" : "File B only"
        case .changed: return chronological ? "Changed" : "Changed A/B"
        case .shared: return "Gemeinsam"
        case .outside: return "Nicht verglichen"
        }
    }

    var isDirectional: Bool { self == .previousOnly || self == .nextOnly }
}

struct ReportMarking {
    let width: Int
    let height: Int
    let pixels: [ReportInk]

    init(_ map: ChangeMap, scan: Bool) {
        width = map.alignedB.width
        height = map.alignedB.height
        pixels = Self.classify(map.categories, width: width, height: height, allowReplacement: !scan)
    }

    func findings(in box: PixelBox) -> [ReportInk] {
        var found: Set<ReportInk> = []
        for y in box.y0..<box.y1 {
            for x in box.x0..<box.x1 {
                found.insert(pixels[y * width + x])
            }
        }
        return ReportInk.findings.filter { found.contains($0) }
    }

    func hasYellowNeighbor(_ i: Int) -> Bool {
        let x = i % width
        return (x > 0 && pixels[i - 1] == .changed)
            || (x + 1 < width && pixels[i + 1] == .changed)
            || (i >= width && pixels[i - width] == .changed)
            || (i + width < pixels.count && pixels[i + width] == .changed)
    }

    /// Keep the engine's directional masks. Mark both contours as a local visual replacement only
    /// when their extents interleave in both axes and each has one plausible partner nearby.
    static func classify(_ raw: [UInt8], width: Int, height: Int, allowReplacement: Bool) -> [ReportInk] {
        var ink = raw.map { ReportInk(rawValue: $0) ?? .shared }
        guard allowReplacement, ink.contains(.previousOnly), ink.contains(.nextOnly) else { return ink }

        var labels = [Int32](repeating: -1, count: raw.count)
        var components: [Component] = []
        for i in ink.indices where ink[i].isDirectional && labels[i] == -1 {
            let category = ink[i], label = Int32(components.count)
            labels[i] = label
            var queue = [i], next = 0
            var x0 = width, x1 = -1, y0 = height, y1 = -1
            while next < queue.count {
                let j = queue[next], x = j % width, y = j / width
                next += 1
                x0 = min(x0, x)
                y0 = min(y0, y)
                x1 = max(x1, x)
                y1 = max(y1, y)
                for yy in max(0, y - 1)...min(height - 1, y + 1) {
                    for xx in max(0, x - 1)...min(width - 1, x + 1) {
                        let neighbor = yy * width + xx
                        if labels[neighbor] == -1 && ink[neighbor] == category {
                            labels[neighbor] = label
                            queue.append(neighbor)
                        }
                    }
                }
            }
            components.append(Component(box: PixelBox(x0, y0, x1 + 1, y1 + 1), count: queue.count))
        }

        // Proximity never considers more than three pixels at report resolution. Count a point
        // once per counterpart, so a single crossing cannot explain an entire extended contour.
        var support: [Pair: Support] = [:]
        for i in labels.indices where labels[i] >= 0 {
            let x = i % width, y = i / width, previous = ink[i] == .previousOnly
            let other: ReportInk = previous ? .nextOnly : .previousOnly
            var nearby: [Int32] = []
            for yy in max(0, y - 3)...min(height - 1, y + 3) {
                let horizontal = 3 - abs(y - yy)
                for xx in max(0, x - horizontal)...min(width - 1, x + horizontal) {
                    let neighbor = yy * width + xx
                    if ink[neighbor] == other, !nearby.contains(labels[neighbor]) {
                        nearby.append(labels[neighbor])
                    }
                }
            }
            for partner in nearby {
                let pair = previous ? Pair(a: labels[i], b: partner) : Pair(a: partner, b: labels[i])
                if previous { support[pair, default: Support()].a += 1 }
                else { support[pair, default: Support()].b += 1 }
            }
        }

        var candidates: [Int32: Int] = [:]
        var strong: [Pair] = []
        for (pair, evidence) in support {
            let a = components[Int(pair.a)], b = components[Int(pair.b)]
            guard a.interleaves(b) else { continue }
            let fractionA = Double(evidence.a) / Double(a.count)
            let fractionB = Double(evidence.b) / Double(b.count)
            // Weaker plausible pairs still veto a competing classification.
            guard fractionA >= 0.08 && fractionB >= 0.08 else { continue }
            candidates[pair.a, default: 0] += 1
            candidates[pair.b, default: 0] += 1
            if evidence.a >= 2 && evidence.b >= 2 && min(fractionA, fractionB) >= 0.22 {
                strong.append(pair)
            }
        }

        var replacements: Set<Int32> = []
        for pair in strong where candidates[pair.a] == 1 && candidates[pair.b] == 1 {
            replacements.insert(pair.a)
            replacements.insert(pair.b)
        }
        for i in labels.indices where labels[i] >= 0 && replacements.contains(labels[i]) {
            ink[i] = .changed
        }
        return ink
    }

    private struct Component {
        let box: PixelBox
        let count: Int

        func interleaves(_ other: Self) -> Bool {
            let x = min(box.x1, other.box.x1) - max(box.x0, other.box.x0)
            let y = min(box.y1, other.box.y1) - max(box.y0, other.box.y0)
            return x >= 2 && y >= 2
                && x * 3 >= min(box.width, other.box.width)
                && y * 3 >= min(box.height, other.box.height)
                && min(count, other.count) * 4 >= max(count, other.count)
        }
    }

    private struct Pair: Hashable { let a: Int32; let b: Int32 }
    private struct Support { var a = 0; var b = 0 }
}
