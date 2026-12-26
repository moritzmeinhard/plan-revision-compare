import Foundation
import PlanEngine

/// Maps an upright PDF (bottom-left origin) into a report pane. Registration
/// operates on pixel centres, with y increasing downwards. Keep the two
/// raster dimensions independent: rounding differs between A and B.
struct SheetPlacement {
    let a, b, c, d, x, y: Double

    init(size: CGSize, grid: CGSize, crop: CGRect, frame: CGRect, pose: Pose,
         preserveAspect: Bool) {
        let sx = grid.width / size.width, sy = grid.height / size.height
        let w = preserveAspect ? size.width * min(sx, sy) : grid.width
        let h = preserveAspect ? size.height * min(sx, sy) : grid.height
        let origin = pose.point((grid.width - w) / 2 - 0.5, (grid.height + h) / 2 - 0.5)
        let k = frame.width / crop.width, l = frame.height / crop.height
        a = k * pose.a * w / size.width
        b = -l * pose.b * w / size.width
        c = k * pose.b * h / size.height
        d = l * pose.a * h / size.height
        x = frame.minX + k * (origin.x + 0.5 - crop.minX)
        y = frame.maxY - l * (origin.y + 0.5 - crop.minY)
    }
}
