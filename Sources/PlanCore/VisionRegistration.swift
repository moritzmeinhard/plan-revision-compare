import CoreGraphics
import CoreML
import PlanEngine
import simd
import Vision

enum VisionRegistration {
    static func proposals(a: Plane, b: Plane) -> [Pose] {
        let edge = 560
        let factor = Double(edge - 2) / Double(max(a.width, a.height, b.width, b.height))
        let shrink = Pose(scale: factor, angle: 0, from: .zero, to: .zero)
        let canvas = CGSize(width: edge, height: edge)
        let center = PixelPoint(x: Double(edge) / 2, y: Double(edge) / 2)
        func image(_ plane: Plane, _ pose: Pose) -> CGImage? {
            let result = plane.warped(width: edge, height: edge, by: pose, background: 0).plane
            return Plane(width: edge, height: edge, pixels: result.pixels.map { 255 - $0 }).grayImage()
        }
        guard let reference = image(a, shrink) else { return [] }
        var output: [Pose] = []
        for quarter in 0..<4 {
            let turn = Pose(scale: 1, angle: Double(quarter) * .pi / 2,
                            from: center, to: center)
            guard let floating = image(b, shrink.followed(by: turn)) else { continue }
            let request = VNHomographicImageRegistrationRequest(targetedCGImage: floating)
            if let devices = try? request.supportedComputeStageDevices,
               let cpu = devices[.main]?.first(where: { device in
                   if case .cpu = device { return true }
                   return false
               }) {
                request.setComputeDevice(cpu, for: .main)
            }
            let handler = VNImageRequestHandler(cgImage: reference)
            guard (try? handler.perform([request])) != nil,
                  let matrix = request.results?.first?.warpTransform else { continue }
            // Evaluate coordinate and request-direction conventions against ink geometry.
            for transform in [matrix, matrix.inverse] {
                for flip in [false, true] {
                    guard let estimate = similarity(transform, center: center, canvas: canvas, flip: flip) else {
                        continue
                    }
                    output.append(turn.followed(by: estimate).atResolution(1 / factor))
                }
            }
        }
        return output
    }

    private static func similarity(_ matrix: simd_float3x3, center: PixelPoint,
                                   canvas: CGSize, flip: Bool) -> Pose? {
        func point(_ x: CGFloat, _ y: CGFloat) -> PixelPoint {
            let p = matrix * SIMD3<Float>(Float(x), Float(flip ? canvas.height - 1 - y : y), 1)
            let py = CGFloat(p.y / p.z)
            return PixelPoint(x: CGFloat(p.x / p.z), y: flip ? canvas.height - 1 - py : py)
        }
        let delta: CGFloat = 40
        let origin = point(center.x, center.y)
        let x1 = point(center.x + delta, center.y)
        let y1 = point(center.x, center.y + delta)
        let a = ((x1.x - origin.x) + (y1.y - origin.y)) / (2 * delta)
        let b = ((x1.y - origin.y) - (y1.x - origin.x)) / (2 * delta)
        let scale = hypot(a, b)
        guard a.isFinite, b.isFinite, origin.x.isFinite, origin.y.isFinite, (0.50...2).contains(scale),
              abs(origin.x - center.x) < canvas.width, abs(origin.y - center.y) < canvas.height else { return nil }
        return Pose(scale: scale, angle: atan2(b, a), from: center, to: origin)
    }
}
