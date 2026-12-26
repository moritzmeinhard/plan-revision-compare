import Foundation
import PlanEngine

/// The detection grid selects where to paint, never the shape of the printed ink.
struct InkClip {
    let side: Int
    let color: ReportInk
    var runs: [CGRect] = []

    func rectangles(grid: CGSize, frame: CGRect) -> [CGRect] {
        let sx = frame.width / grid.width, sy = frame.height / grid.height
        return runs.map {
            CGRect(x: frame.minX + $0.minX * sx, y: frame.maxY - $0.maxY * sy,
                   width: $0.width * sx, height: $0.height * sy)
        }
    }
}

extension ReportMarking {
    func inkClips(_ map: ChangeMap) -> [InkClip] {
        var clips = [InkClip(side: 0, color: .previousOnly), InkClip(side: 1, color: .nextOnly),
                     InkClip(side: 0, color: .changed), InkClip(side: 1, color: .changed)]
        var indices = [UInt8](repeating: 0, count: pixels.count)
        // Allow subpixel edges to finish in adjacent paper, never in another
        // change, shared linework or the excluded margin. Keep A/B separate.
        for i in pixels.indices where pixels[i].isDirectional || pixels[i] == .changed {
            let code = map.categories[i] + (pixels[i] == .changed ? 2 : 0)
            indices[i] = code
            let x = i % width, y = i / width
            for row in max(0, y-1)...min(height-1, y+1) {
                for col in max(0, x-1)...min(width-1, x+1) {
                    let j = row * width + col
                    if pixels[j] == .shared && map.strength[j] < 31 && indices[j] == 0 {
                        indices[j] = code
                    }
                }
            }
        }
        // Merge identical runs on successive rows (walls, vertical strokes).
        var lastRun = [Int](repeating: -1, count: width)
        var count = 0
        for y in 0..<height {
            var x = 0
            while x < width {
                let start = x, code = indices[y * width + x]
                x += 1
                guard code > 0 else { continue }
                while x < width && indices[y * width + x] == code { x += 1 }
                let layer = Int(code) - 1
                let prior = lastRun[start]
                if prior >= 0, prior < clips[layer].runs.count {
                    let rect = clips[layer].runs[prior]
                    if rect.minX == CGFloat(start), rect.width == CGFloat(x - start), rect.maxY == CGFloat(y) {
                        clips[layer].runs[prior].size.height += 1
                        continue
                    }
                }
                // Bound PDF path complexity on dense or noisy sheets.
                count += 1
                guard count <= 16000 else { return [] }
                lastRun[start] = clips[layer].runs.count
                clips[layer].runs.append(CGRect(x: start, y: y, width: x-start, height: 1))
            }
        }
        return clips.filter { !$0.runs.isEmpty }
    }
}
