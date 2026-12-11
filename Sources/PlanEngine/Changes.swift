import Foundation

public struct ChangeMap {
    public let regions: [PixelBox]
    public let categories: [UInt8]
    public let strength: [UInt8]
    public let alignedB: Plane

    /// Categories are background/shared, A, B, or outside the common sheet area.
    public static func detect(a: Plane, b: Plane, registration: Registration, scan: Bool) -> ChangeMap {
        let w = a.width, h = a.height
        if registration.pose.isIdentity, w == b.width, h == b.height, a.pixels == b.pixels {
            let blank = [UInt8](repeating: 0, count: a.pixels.count)
            return ChangeMap(regions: [], categories: blank, strength: a.pixels, alignedB: b)
        }
        let aligned = registration.pose.isIdentity && a.width == b.width && a.height == b.height
            ? (plane: b, valid: [UInt8](repeating: 1, count: a.pixels.count))
            : b.warped(width: w, height: h, by: registration.pose, background: 0)
        let target = aligned.plane
        let radius = scan ? 3 : (registration.pose.approximatelyIdentity() ? 1 : 2)
        let inkFloor: UInt8 = scan ? 76 : 31
        let distanceA = a.distanceToInk(threshold: inkFloor, limit: 8)
        let distanceB = target.distanceToInk(threshold: inkFloor, limit: 8)
        let tile = max(18, max(w, h) / 90)
        let columns = (w + tile - 1) / tile
        let rows = (h + tile - 1) / tile
        var counts = [Int](repeating: 0, count: columns * rows)
        var categories = [UInt8](repeating: 0, count: a.pixels.count)
        var strength = categories
        for y in 0..<h {
            for x in 0..<w {
                let i = y * w + x
                let left = a.pixels[i], right = target.pixels[i]
                strength[i] = max(left, right)
                if aligned.valid[i] == 0 {
                    categories[i] = 3
                } else if left >= inkFloor && distanceB[i] > radius {
                    categories[i] = 1
                    counts[(y / tile) * columns + x / tile] += 1
                } else if right >= inkFloor && distanceA[i] > radius {
                    categories[i] = 2
                    counts[(y / tile) * columns + x / tile] += 1
                }
            }
        }
        let minPixels = scan ? 9 : 2
        var active = counts.map { $0 >= minPixels }
        // Keep weak boundary pixels only next to tiles with a repeatable signal.
        for y in 0..<h {
            for x in 0..<w {
                let i = y * w + x
                if categories[i] == 1 || categories[i] == 2,
                   !active[(y / tile) * columns + x / tile] {
                    categories[i] = 0
                }
            }
        }
        var regions: [PixelBox] = []
        for start in active.indices where active[start] {
            var pending = [start]
            active[start] = false
            var head = 0
            var minX = w, minY = h, maxX = -1, maxY = -1
            while head < pending.count {
                let current = pending[head]
                head += 1
                let cx = current % columns, cy = current / columns
                for y in max(0, cy - 1)...min(rows - 1, cy + 1) {
                    for x in max(0, cx - 1)...min(columns - 1, cx + 1) {
                        let j = y * columns + x
                        if active[j] { active[j] = false; pending.append(j) }
                    }
                }
                for y in (cy * tile)..<min(h, (cy + 1) * tile) {
                    for x in (cx * tile)..<min(w, (cx + 1) * tile) {
                        let kind = categories[y * w + x]
                        if kind == 1 || kind == 2 {
                            minX = min(minX, x)
                            minY = min(minY, y)
                            maxX = max(maxX, x)
                            maxY = max(maxY, y)
                        }
                    }
                }
            }
            if maxX >= minX {
                regions.append(PixelBox(minX, minY, maxX + 1, maxY + 1))
            }
        }
        return ChangeMap(regions: regions.sorted { ($0.y0 / tile, $0.x0) < ($1.y0 / tile, $1.x0) },
                         categories: categories, strength: strength, alignedB: target)
    }
}

private extension Pose {
    var isIdentity: Bool { a == 1 && b == 0 && tx == 0 && ty == 0 }
}
