import Foundation
import PlanEngine

struct FindingText {
    let a: String
    let b: String
    var titleBlock = false

    static func detailGroups(_ flags: [Bool]) -> [[Int]] {
        [false, true].flatMap { flag -> [[Int]] in
            let indices = flags.indices.filter { flags[$0] == flag }
            return stride(from: 0, to: indices.count, by: 2).map {
                Array(indices[$0..<min($0 + 2, indices.count)])
            }
        }
    }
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
            let admin = a.isTitleField(old, matching: new, on: b, area: combined)
            result[index] = FindingText(a: old.value, b: new.value, titleBlock: admin)
        }
        return result
    }

    private func isTitleField(_ old: Run, matching new: Run, on other: NativePageText, area: PixelBox) -> Bool {
        let field = #/(?i)^(Revision|Issue Date)[ :]+([0-9]{1,4}|[0-9]{4}-[0-9]{2}-[0-9]{2})$/#
        guard let before = old.value.wholeMatch(of: field), let after = new.value.wholeMatch(of: field),
              before.1 == after.1, before.2 != after.2,
              (before.1.lowercased() == "revision") == (before.2.count <= 4),
              before.2.count == after.2.count, abs(old.box.x1 - new.box.x1) <= max(3, area.height / 4),
              area.x0 > full.width * 2 / 3, area.y0 > full.height * 2 / 3,
              area.width < full.width / 4, area.height < full.height / 24 else { return false }
        let guardBox = area.expanded(by: max(8, area.height / 2), width: full.width, height: full.height)
        for y in guardBox.y0..<guardBox.y1 {
            let start = y * full.width + guardBox.x0
            let range = start..<(start + guardBox.width)
            guard geometry.pixels[range] == other.geometry.pixels[range] else { return false }
        }
        func anchors(_ page: NativePageText) -> [String] {
            let local = page.runs.filter {
                abs($0.box.x0 - area.x0) < 12 && abs($0.box.y0 - area.y0) < full.height / 5
            }
            guard local.filter({ $0.value.wholeMatch(of: field)?.1 == before.1 }).count == 1,
                  local.filter({ $0.box.x0 < guardBox.x1 && $0.box.x1 > guardBox.x0 &&
                      $0.box.y0 < guardBox.y1 && $0.box.y1 > guardBox.y0 }).count == 1 else { return [] }
            return local.filter {
                $0.value.wholeMatch(of: #/(?i)^(?:Sheet|Drawing No\.?)[ :]+[A-Z]+[-.][0-9]+$/#) != nil ||
                $0.value.wholeMatch(of: #/(?i)^Scale[ :]+1:[0-9]+$/#) != nil
            }.sorted { $0.box.y0 < $1.box.y0 }.map { "\($0.value)@\($0.box.x0),\($0.box.y0)" }
        }
        let labels = anchors(self)
        return labels.count == 2 && labels.filter { $0.lowercased().hasPrefix("scale") }.count == 1 &&
            labels == anchors(other)
    }
}
