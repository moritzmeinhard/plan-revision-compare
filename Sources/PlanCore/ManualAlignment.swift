import Foundation
import PlanEngine

public struct AlignmentPreview: Codable {
    public let token: String
    public let caption: String
    public let next: Int
    public let images: [Data]
}

public enum AlignmentCommand {
    public static func execute(_ args: [String],
        preview: ([String], Int) throws -> AlignmentPreview,
        repair: ([String], String, [Double]) throws -> URL) throws -> Bool {
        guard let command = args.first, ["--alignment-preview", "--alignment-apply"].contains(command) else { return false }
        let paths = Array(args.suffix(2))
        if command == "--alignment-preview", args.count == 4, let start = Int(args[1]) {
            FileHandle.standardOutput.write(try JSONEncoder().encode(preview(paths, start)))
        } else if command == "--alignment-apply", args.count == 12 {
            let points = args[2..<10].compactMap { Double($0) }
            print(try repair(paths, args[1], points).path)
        } else { throw CompareError.alignment }
        return true
    }
}

struct ManualAlignment {
    let token: String
    let points: [Double]

    func selected(_ matches: [SheetMatch]) throws -> [SheetMatch] {
        let parts = token.split(separator: "-")
        guard parts.count == 3, let i = Int(parts[0]), let j = Int(parts[1]),
              let match = matches.first(where: {
                  if case let .pair(a, b, _) = $0 { return i == a && j == b }
                  return false
              }) else { throw CompareError.alignment }
        return [match]
    }

    func apply(_ selection: PlanSelection, i: Int, j: Int, a: Plane, b: Plane,
               automatic: Registration?) throws -> Registration {
        guard automatic == nil, token == Self.key(selection, i, j, a, b),
              let result = RegistrationSearch.manual(a, b, points: points) else { throw CompareError.alignment }
        return result
    }

    static func preview(selection: PlanSelection, matches: [SheetMatch], start: Int,
                        render: (Int, Int, Int) throws -> (Plane, Plane),
                        scan: (Int, Int) -> (Bool, Bool),
                        proposals: (Plane, Plane) -> [Pose]) throws -> AlignmentPreview {
        guard matches.indices.contains(start) else { throw CompareError.noRepair }
        for index in start..<matches.count {
            guard case let .pair(i, j, _) = matches[index] else { continue }
            let (a, b) = try render(i, j, 2304)
            if a.width == b.width && a.height == b.height && a.pixels == b.pixels { continue }
            let (scanA, scanB) = scan(i, j)
            let lhs = a.normalized(scan: scanA), rhs = b.normalized(scan: scanB)
            guard RegistrationSearch.register(lhs, rhs, scan: scanA || scanB, proposals: { proposals(lhs, rhs) }) == nil
            else { continue }
            let (left, right) = try render(i, j, 1200)
            let caption = "\(selection.a.lastPathComponent) · p. \(i + 1)    /    \(selection.b.lastPathComponent) · p. \(j + 1)"
            return AlignmentPreview(token: key(selection, i, j, a, b), caption: caption, next: index + 1,
                                    images: [bitmap(left), bitmap(right)])
        }
        throw CompareError.noRepair
    }

    private static func key(_ selection: PlanSelection, _ i: Int, _ j: Int, _ a: Plane, _ b: Plane) -> String {
        var hash: UInt64 = 14695981039346656037
        func mix(_ bytes: [UInt8]) {
            for byte in bytes { hash = (hash ^ UInt64(byte)) &* 1099511628211 }
        }
        mix(Array("\(selection.a.path)\0\(selection.b.path)\0\(a.width),\(a.height),\(b.width),\(b.height)".utf8))
        mix(a.pixels)
        mix(b.pixels)
        return "\(i)-\(j)-\(hash)"
    }

    private static func bitmap(_ plane: Plane) -> Data {
        let stride = (plane.width + 3) & ~3
        let imageSize = stride * plane.height
        let offset = 54 + 256 * 4
        var data = Data([66, 77])
        for number in [offset + imageSize, 0, offset, 40, plane.width, plane.height, 0x80001, 0,
                       imageSize, 0, 0, 256, 0] {
            var word = UInt32(number).littleEndian
            withUnsafeBytes(of: &word) { data.append(contentsOf: $0) }
        }
        for value in UInt8.min...UInt8.max { data.append(contentsOf: [value, value, value, 0]) }
        for row in (0..<plane.height).reversed() {
            let start = row * plane.width
            data.append(contentsOf: plane.pixels[start..<(start + plane.width)])
            data.append(contentsOf: repeatElement(UInt8(0), count: stride - plane.width))
        }
        return data
    }
}
