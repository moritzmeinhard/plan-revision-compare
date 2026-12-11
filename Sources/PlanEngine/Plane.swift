import Foundation

public struct Plane {
    public let width: Int
    public let height: Int
    public let pixels: [UInt8]

    public init(width: Int, height: Int, pixels: [UInt8]) {
        precondition(width > 0 && height > 0 && pixels.count == width * height)
        (self.width, self.height, self.pixels) = (width, height, pixels)
    }

    public var diagonal: Double { hypot(Double(width), Double(height)) }

    public func bounds(above threshold: UInt8) -> PixelBox? {
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width where pixels[y * width + x] > threshold {
                minX = min(minX, x)
                minY = min(minY, y)
                maxX = max(maxX, x)
                maxY = y
            }
        }
        guard maxX >= minX else { return nil }
        return PixelBox(minX, minY, maxX + 1, maxY + 1)
    }

    public func normalized(scan: Bool) -> Plane {
        guard scan else { return Plane(width: width, height: height, pixels: pixels.map { 255 - $0 }) }
        var histogram = [Int](repeating: 0, count: 256)
        for value in pixels { histogram[Int(value)] += 1 }
        func percentile(_ fraction: Double) -> Int {
            let count = max(1, Int(Double(pixels.count) * fraction))
            var cumulative = 0
            return histogram.firstIndex { tally in
                cumulative += tally
                return cumulative >= count
            } ?? 255
        }
        let background = percentile(0.90)
        let dark = percentile(0.012)
        // Keep almost flat pages nearly flat rather than expanding sensor noise.
        let range = max(35, background - dark)
        let lookup = (0...255).map { value in
            UInt8(clamping: max(0, background - value - 5) * 255 / range)
        }
        return Plane(width: width, height: height, pixels: pixels.map { lookup[Int($0)] })
    }

    public func warped(width outputWidth: Int, height outputHeight: Int, by pose: Pose,
                       background: UInt8) -> (plane: Plane, valid: [UInt8]) {
        let inverse = pose.inverse
        var output = [UInt8](repeating: background, count: outputWidth * outputHeight)
        var valid = [UInt8](repeating: 0, count: output.count)
        for y in 0..<outputHeight {
            let origin = inverse.point(0, Double(y))
            for x in 0..<outputWidth {
                let sx = origin.x + inverse.a * Double(x)
                let sy = origin.y + inverse.b * Double(x)
                guard sx >= 0, sy >= 0, sx <= Double(width - 1), sy <= Double(height - 1) else { continue }
                let index = y * outputWidth + x
                let ix = Int(sx), iy = Int(sy)
                let right = min(ix + 1, width - 1)
                let below = min(iy + 1, height - 1)
                let fx = sx - Double(ix), fy = sy - Double(iy)
                let top = Double(pixels[iy * width + ix]) * (1 - fx) + Double(pixels[iy * width + right]) * fx
                let bottom = Double(pixels[below * width + ix]) * (1 - fx) + Double(pixels[below * width + right]) * fx
                output[index] = UInt8(clamping: Int((top * (1 - fy) + bottom * fy).rounded()))
                valid[index] = 1
            }
        }
        return (Plane(width: outputWidth, height: outputHeight, pixels: output), valid)
    }

    /// Integer Manhattan distance, truncated because alignment only needs local neighborhoods.
    func distanceToInk(threshold: UInt8, limit: UInt8) -> [UInt8] {
        var distance = pixels.map { $0 >= threshold ? UInt8(0) : limit }
        for y in 0..<height {
            for x in 0..<width {
                let i = y * width + x
                if x > 0 { distance[i] = min(distance[i], distance[i - 1] + 1) }
                if y > 0 { distance[i] = min(distance[i], distance[i - width] + 1) }
            }
        }
        for y in (0..<height).reversed() {
            for x in (0..<width).reversed() {
                let i = y * width + x
                if x + 1 < width { distance[i] = min(distance[i], distance[i + 1] + 1) }
                if y + 1 < height { distance[i] = min(distance[i], distance[i + width] + 1) }
            }
        }
        return distance
    }
}
