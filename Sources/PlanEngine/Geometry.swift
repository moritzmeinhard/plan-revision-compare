import Foundation

public struct PixelPoint {
    public let x: Double
    public let y: Double
    public static let zero = PixelPoint(x: 0, y: 0)

    public init(x: Double, y: Double) {
        (self.x, self.y) = (x, y)
    }
}

public struct PixelBox: Equatable {
    public let x0: Int
    public let y0: Int
    public let x1: Int
    public let y1: Int
    public var width: Int { x1 - x0 }
    public var height: Int { y1 - y0 }
    public var center: PixelPoint { PixelPoint(x: Double(x0 + x1) / 2, y: Double(y0 + y1) / 2) }

    public init(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) {
        (self.x0, self.y0, self.x1, self.y1) = (x0, y0, x1, y1)
    }

    /// Shows up to one additional crop width or height at the existing magnification.
    public func excerpt(inWidth width: Int, height: Int, paneAspect: Double) -> PixelBox {
        let padded = expanded(by: max(32, max(self.width, self.height) / 5), width: width, height: height)
        let availableWidth = min(width, padded.width * 2)
        let availableHeight = min(height, padded.height * 2)
        let cropWidth = max(padded.width, Int(min(Double(availableWidth), Double(padded.height) * paneAspect)))
        let cropHeight = max(padded.height, Int(min(Double(availableHeight), Double(padded.width) / paneAspect)))
        let left = min(max(0, padded.x0 - (cropWidth - padded.width) / 2), width - cropWidth)
        let top = min(max(0, padded.y0 - (cropHeight - padded.height) / 2), height - cropHeight)
        return PixelBox(left, top, left + cropWidth, top + cropHeight)
    }

    public func expanded(by padding: Int, width: Int, height: Int) -> PixelBox {
        PixelBox(max(0, x0 - padding), max(0, y0 - padding),
                 min(width, x1 + padding), min(height, y1 + padding))
    }
}

/// Similarity transform from B pixels to A pixels, measured from top left.
public struct Pose {
    public var a: Double
    public var b: Double
    public var tx: Double
    public var ty: Double
    public static let identity = Pose(a: 1, b: 0, tx: 0, ty: 0)
    public var scale: Double { hypot(a, b) }

    public init(a: Double, b: Double, tx: Double, ty: Double) {
        (self.a, self.b, self.tx, self.ty) = (a, b, tx, ty)
    }

    public init(scale: Double, angle: Double, from: PixelPoint, to: PixelPoint) {
        let a = scale * cos(angle)
        let b = scale * sin(angle)
        self.init(a: a, b: b, tx: to.x - a * from.x + b * from.y,
                  ty: to.y - b * from.x - a * from.y)
    }

    public func point(_ x: Double, _ y: Double) -> PixelPoint {
        PixelPoint(x: a * x - b * y + tx, y: b * x + a * y + ty)
    }

    public var inverse: Pose {
        let denominator = a * a + b * b
        return Pose(a: a / denominator, b: -b / denominator,
                    tx: (-a * tx - b * ty) / denominator,
                    ty: (b * tx - a * ty) / denominator)
    }

    public func followed(by next: Pose) -> Pose {
        let origin = next.point(tx, ty)
        return Pose(a: next.a * a - next.b * b, b: next.b * a + next.a * b,
                    tx: origin.x, ty: origin.y)
    }

    public func atResolution(_ factor: Double) -> Pose {
        Pose(a: a, b: b, tx: tx * factor, ty: ty * factor)
    }

    public func approximatelyIdentity() -> Bool {
        abs(a - 1) < 0.0004 && abs(b) < 0.0004 && abs(tx) < 0.6 && abs(ty) < 0.6
    }
}
