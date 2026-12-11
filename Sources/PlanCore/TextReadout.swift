import Foundation
import PlanEngine

struct FindingText {
    let a: String
    let b: String
}

struct NativePageText {
    struct Run {
        let value: String
        let box: PixelBox
    }

    let full: Plane
    let geometry: Plane
    let runs: [Run]

    static func changes(a: NativePageText?, b: NativePageText?, registration: Registration,
                        regions: [PixelBox]) -> [Int: FindingText] {
        let pose = registration.pose
        guard regions.count <= 512, let a, let b, !registration.partialOverlap,
              abs(pose.a - 1) < 0.000001, abs(pose.b) < 0.000001,
              abs(pose.tx) < 0.05, abs(pose.ty) < 0.05,
              a.full.width == b.full.width, a.full.height == b.full.height else { return [:] }
        let width = a.full.width, height = a.full.height
        func contains(_ lhs: PixelBox, _ rhs: PixelBox) -> Bool {
            lhs.x0 <= rhs.x0 && lhs.y0 <= rhs.y0 && lhs.x1 >= rhs.x1 && lhs.y1 >= rhs.y1
        }
        func overlap(_ lhs: PixelBox, _ rhs: PixelBox) -> Bool {
            lhs.x0 < rhs.x1 && rhs.x0 < lhs.x1 && lhs.y0 < rhs.y1 && rhs.y0 < lhs.y1
        }
        var result: [Int: FindingText] = [:]
        for (index, region) in regions.enumerated() {
            let lhs = a.runs.filter { overlap($0.box, region) }
            let rhs = b.runs.filter { overlap($0.box, region) }
            guard lhs.count == 1, rhs.count == 1, let old = lhs.first, let new = rhs.first,
                  !old.value.isEmpty, !new.value.isEmpty, old.value != new.value,
                  abs(old.box.x0 - new.box.x0) <= 3,
                  abs(old.box.y0 - new.box.y0) <= 4, abs(old.box.y1 - new.box.y1) <= 4 else { continue }
            let combined = PixelBox(min(old.box.x0, new.box.x0), min(old.box.y0, new.box.y0),
                                    max(old.box.x1, new.box.x1), max(old.box.y1, new.box.y1))
            guard contains(combined.expanded(by: 3, width: width, height: height), region),
                  regions.lazy.filter({ overlap(combined, $0) }).prefix(2).count == 1 else { continue }
            var supported = 0
            var hasOld = false, hasNew = false, intact = true
            for y in region.y0..<region.y1 {
                for x in region.x0..<region.x1 {
                    let p = y * width + x
                    let backgroundA = Int(a.geometry.pixels[p]), backgroundB = Int(b.geometry.pixels[p])
                    guard abs(backgroundA - backgroundB) < 12 else { intact = false; break }
                    let inkA = max(0, backgroundA - Int(a.full.pixels[p]))
                    let inkB = max(0, backgroundB - Int(b.full.pixels[p]))
                    hasOld = hasOld || inkA >= 35
                    hasNew = hasNew || inkB >= 35
                    if abs(inkA - inkB) >= 35 { supported += 1 }
                }
                if !intact { break }
            }
            guard intact, hasOld, hasNew, supported >= 3 else { continue }
            result[index] = FindingText(a: old.value, b: new.value)
        }
        return result
    }
}
