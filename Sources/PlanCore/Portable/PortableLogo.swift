import Foundation

/// The settings UI flattens approved PNG/JPEG inputs to this bounded JPEG representation.
struct PortableLogo {
    let bytes: Data
    let width: Int
    let height: Int
    let gray: Bool

    init?(_ directory: URL?) {
        guard let path = directory?.appendingPathComponent("Report Logo.jpg"),
              let size = (try? path.resourceValues(forKeys: [.fileSizeKey]))?.fileSize,
              (30...1_500_000).contains(size), let bytes = try? Data(contentsOf: path),
              (30...1_500_000).contains(bytes.count), bytes.prefix(2) == Data([255,216]),
              bytes.suffix(2) == Data([255,217]) else { return nil }
        var i = 2
        while i < bytes.count-8 {
            guard bytes[i] == 255 else { return nil }
            while i < bytes.count && bytes[i] == 255 { i += 1 }
            guard i + 8 < bytes.count else { return nil }
            let marker = bytes[i]; i += 1
            if marker == 0xDA || marker == 0xD9 { return nil }
            let length = Int(bytes[i])*256 + Int(bytes[i+1])
            guard length >= 2, i+length <= bytes.count else { return nil }
            if [0xC0,0xC1,0xC2].contains(marker) {
                guard length >= 8, bytes[i+2] == 8 else { return nil }
                let h = Int(bytes[i+3])*256 + Int(bytes[i+4])
                let w = Int(bytes[i+5])*256 + Int(bytes[i+6])
                let channels = bytes[i+7]
                guard (1...1600).contains(w), (1...1600).contains(h), channels == 1 || channels == 3 else { return nil }
                self.bytes=bytes; width=w; height=h; gray=channels == 1
                return
            }
            i += length
        }
        return nil
    }
}
