import Foundation

public struct Registration {
    public let pose: Pose
    public let partialOverlap: Bool
    public fileprivate(set) var manual = false

    public static let identity = Registration(pose: .identity, partialOverlap: false)
}

public enum RegistrationSearch {
    public static func register(_ a: Plane, _ b: Plane, scan: Bool,
                                proposals: () -> [Pose]) -> Registration? {
        let threshold: UInt8 = scan ? 74 : 85
        guard let boundsA = a.bounds(above: threshold), let boundsB = b.bounds(above: threshold),
              boundsA.width > 20, boundsA.height > 20,
              boundsB.width > 20, boundsB.height > 20 else { return nil }

        let left = InkSamples(a, threshold: threshold)
        let right = InkSamples(b, threshold: threshold)
        guard left.isDistributed, right.isDistributed else { return nil }
        let minimum = scan ? 0.79 : 0.83
        let radius: Double = scan ? 3.2 : 2.3
        func measure(_ pose: Pose) -> Evidence {
            let fromB = left.compare(points: right.points, using: pose, radius: radius)
            let fromA = right.compare(points: left.points, using: pose.inverse, radius: radius)
            return Evidence(soft: min(fromA.soft, fromB.soft),
                            close: min(fromA.close, fromB.close),
                            coverage: min(fromA.coverage, fromB.coverage))
        }

        let direct = measure(.identity)
        if direct.close >= 0.995 && direct.soft > 0.987 &&
            a.width == b.width && a.height == b.height {
            return Registration(pose: .identity, partialOverlap: false)
        }

        var candidates: [Pose] = [.identity]
        let reference = left.projectedBounds(angle: 0)
        for quarter in 0..<4 {
            for skew in [0.0, -1, 1, -2, 2, -3.5, 3.5, -5, 5, -8, 8, -12, 12] {
                let angle = (Double(quarter) * 90 + skew) * .pi / 180
                let moving = right.projectedBounds(angle: angle)
                let byWidth = reference.width / moving.width
                let byHeight = reference.height / moving.height
                for scale in [sqrt(byWidth * byHeight), byWidth, byHeight, 1] where (0.50...2).contains(scale) {
                    let translation = PixelPoint(x: reference.center.x - moving.center.x * scale,
                                                 y: reference.center.y - moving.center.y * scale)
                    candidates.append(Pose(scale: scale, angle: angle, from: .zero, to: translation))
                }
            }
        }
        let rough = candidates.map { ($0, measure($0)) }.sorted { $0.1.rank > $1.1.rank }
        if rough.first?.1.soft ?? 0 < 0.96 {
            candidates.append(contentsOf: proposals().filter { (0.50...2).contains($0.scale) })
        }

        candidates = candidates.map { ($0, measure($0)) }.sorted { $0.1.rank > $1.1.rank }.prefix(5).map(\.0)
        var best = (Pose.identity, direct)
        for candidate in candidates {
            let refined = refine(candidate, center: boundsB.center, diagonal: a.diagonal, measure: measure)
            if refined.1.rank > best.1.rank { best = refined }
        }

        guard best.1.close >= minimum, best.1.coverage >= 0.70 else { return nil }
        let pose = best.0.approximatelyIdentity() && a.width == b.width && a.height == b.height ? .identity : best.0
        let overlapA = frameOverlap(in: a, candidate: b, mapping: pose.inverse)
        let overlapB = frameOverlap(in: b, candidate: a, mapping: pose)
        guard min(overlapA, overlapB) >= 0.54 else { return nil }
        return Registration(pose: pose, partialOverlap: min(overlapA, overlapB) < 0.965)
    }

    private static func refine(_ initial: Pose, center: PixelPoint, diagonal: Double,
                               measure: (Pose) -> Evidence) -> (Pose, Evidence) {
        var pose = initial
        var evidence = measure(initial)
        for step in [12.0, 5, 2, 0.8, 0.32] {
            for _ in 0..<3 {
                let current = pose.point(center.x, center.y)
                let angle = atan2(pose.b, pose.a)
                let angleStep = step * 2 / diagonal
                let translations: [(Double, Double)] = [
                    (step, 0), (-step, 0), (0, step), (0, -step)
                ]
                var neighbors = translations.map { dx, dy in
                    Pose(a: pose.a, b: pose.b, tx: pose.tx + dx, ty: pose.ty + dy)
                }
                for sign in [-1.0, 1] {
                    neighbors.append(Pose(scale: pose.scale, angle: angle + sign * angleStep,
                                          from: center, to: current))
                    neighbors.append(Pose(scale: pose.scale * (1 + sign * angleStep), angle: angle,
                                          from: center, to: current))
                }
                var changed = false
                for other in neighbors where (0.50...2).contains(other.scale) {
                    let result = measure(other)
                    if result.rank > evidence.rank + 0.00005 {
                        (pose, evidence, changed) = (other, result, true)
                    }
                }
                if !changed { break }
            }
        }
        return (pose, evidence)
    }

    public static func manual(_ a: Plane, _ b: Plane, points: [Double]) -> Registration? {
        guard points.count == 8, points.allSatisfy({ (0...1).contains($0) }) else { return nil }
        func segment(_ plane: Plane, offset: Int) -> (PixelPoint, Double, Double) {
            let origin = PixelPoint(x: points[offset] * Double(plane.width), y: points[offset + 1] * Double(plane.height))
            let dx = points[offset + 2] * Double(plane.width) - origin.x
            let dy = points[offset + 3] * Double(plane.height) - origin.y
            return (origin, hypot(dx, dy), atan2(dy, dx))
        }
        let (startA, lengthA, angleA) = segment(a, offset: 0)
        let (startB, lengthB, angleB) = segment(b, offset: 4)
        guard lengthA >= a.diagonal * 0.1, lengthB >= b.diagonal * 0.1,
              (0.25...4).contains(lengthA / lengthB) else { return nil }
        let pose = Pose(scale: lengthA / lengthB, angle: angleA - angleB, from: startB, to: startA)
        let overlap = min(frameOverlap(in: a, candidate: b, mapping: pose.inverse),
                          frameOverlap(in: b, candidate: a, mapping: pose))
        guard overlap >= 0.54 else { return nil }
        return Registration(pose: pose, partialOverlap: overlap < 0.965, manual: true)
    }

    private static func frameOverlap(in frame: Plane, candidate: Plane, mapping: Pose) -> Double {
        var valid = 0
        for y in 0..<24 {
            for x in 0..<24 {
                let point = mapping.point((Double(x) + 0.5) * Double(frame.width) / 24,
                                          (Double(y) + 0.5) * Double(frame.height) / 24)
                if point.x >= 0, point.y >= 0, point.x < Double(candidate.width), point.y < Double(candidate.height) {
                    valid += 1
                }
            }
        }
        return Double(valid) / (24 * 24)
    }
}

private struct Evidence {
    var soft: Double
    var close: Double
    var coverage: Double
    var rank: Double { soft * (0.65 + 0.35 * coverage) }
}

private struct InkSamples {
    let width: Int
    let height: Int
    let distances: [UInt8]
    let points: [PixelPoint]
    let isDistributed: Bool

    init(_ plane: Plane, threshold: UInt8) {
        (width, height) = (plane.width, plane.height)
        distances = plane.distanceToInk(threshold: threshold, limit: 18)
        let count = plane.pixels.reduce(0) { $0 + ($1 >= threshold ? 1 : 0) }
        let stride = max(1, count / 4_000)
        var points: [PixelPoint] = []
        var occupied: Set<Int> = []
        var position = 0
        for i in plane.pixels.indices where plane.pixels[i] >= threshold {
            if position.isMultiple(of: stride) {
                let x = i % width, y = i / width
                points.append(PixelPoint(x: Double(x), y: Double(y)))
                occupied.insert((y * 5 / height) * 5 + x * 5 / width)
            }
            position += 1
        }
        self.points = points
        isDistributed = points.count >= 70 && occupied.count >= 5
    }

    func projectedBounds(angle: Double) -> (center: PixelPoint, width: Double, height: Double) {
        let sinAngle = sin(angle), cosAngle = cos(angle)
        var minX = Double.infinity, minY = Double.infinity
        var maxX = -Double.infinity, maxY = -Double.infinity
        for p in points {
            let x = cosAngle * p.x - sinAngle * p.y
            let y = sinAngle * p.x + cosAngle * p.y
            minX = min(minX, x)
            minY = min(minY, y)
            maxX = max(maxX, x)
            maxY = max(maxY, y)
        }
        return (PixelPoint(x: (minX + maxX) / 2, y: (minY + maxY) / 2), maxX - minX, maxY - minY)
    }

    func compare(points: [PixelPoint], using pose: Pose, radius: Double) -> Evidence {
        var close = 0, covered = 0
        var soft = 0.0
        for p in points {
            let target = pose.point(p.x, p.y)
            guard target.x >= 0, target.y >= 0,
                  target.x < Double(width - 1), target.y < Double(height - 1) else { continue }
            let x = Int(target.x), y = Int(target.y)
            let index = y * width + x
            let fx = target.x - Double(x), fy = target.y - Double(y)
            let top = Double(distances[index]) * (1 - fx) + Double(distances[index + 1]) * fx
            let bottom = Double(distances[index + width]) * (1 - fx) + Double(distances[index + width + 1]) * fx
            let d = top * (1 - fy) + bottom * fy
            covered += 1
            if d <= radius { close += 1 }
            soft += max(0, 1 - d / 12)
        }
        let denom = Double(max(1, covered))
        return Evidence(soft: soft / denom, close: Double(close) / denom,
                        coverage: Double(covered) / Double(points.count))
    }
}
