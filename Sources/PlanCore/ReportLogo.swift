import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

extension ReportSettingsStore {
    private var logoFile: URL { directory.appendingPathComponent("Report Logo.png") }

    public func loadLogo() -> CGImage? {
        // A missing, inaccessible or invalid optional logo never prevents a report.
        try? LogoImage.load(logoFile, stored: true)
    }

    @discardableResult
    public func importLogo(from source: URL) throws -> CGImage {
        let image = try LogoImage.load(source, stored: false)
        let png = NSMutableData()
        guard let encoder = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil) else {
            throw ReportLogoError.encoding
        }
        CGImageDestinationAddImage(encoder, image, nil)
        guard CGImageDestinationFinalize(encoder) else { throw ReportLogoError.encoding }
        try write(png as Data, to: logoFile)
        return image
    }

    public func removeLogo() throws {
        do {
            try FileManager.default.removeItem(at: logoFile)
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return
        }
    }
}

public enum ReportLogoError: LocalizedError {
    case format, size, encoding

    public var errorDescription: String? {
        switch self {
        case .format: return "Choose a readable PNG or JPEG image."
        case .size: return "The image is too large. Choose a smaller file."
        case .encoding: return "Could not save the logo as a PNG."
        }
    }
}

private enum LogoImage {
    static let outputEdge = 960

    static func load(_ file: URL, stored: Bool) throws -> CGImage {
        let values = try file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize else { throw ReportLogoError.format }
        let maxBytes = (stored ? 5 : 20) * 1024 * 1024
        guard size <= maxBytes else { throw ReportLogoError.size }
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: maxBytes + 1), !data.isEmpty else { throw ReportLogoError.format }
        guard data.count <= maxBytes else { throw ReportLogoError.size }
        let noCache = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, noCache),
              CGImageSourceGetCount(source) == 1, let type = CGImageSourceGetType(source) else { throw ReportLogoError.format }
        let identifier = type as String
        guard identifier == UTType.png.identifier || (!stored && identifier == UTType.jpeg.identifier),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { throw ReportLogoError.format }
        let maxEdge = stored ? outputEdge : 16_384
        guard (1...maxEdge).contains(width), (1...maxEdge).contains(height),
              width * height <= 64_000_000 else { throw ReportLogoError.size }

        if stored {
            guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete else { throw ReportLogoError.format }
            return image
        }

        let thumbnailOptions = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: outputEdge,
            kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions),
              CGImageSourceGetStatusAtIndex(source, 0) == .statusComplete,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let canvas = CGContext(data: nil, width: thumbnail.width, height: thumbnail.height,
                                     bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw ReportLogoError.format }
        canvas.draw(thumbnail, in: CGRect(x: 0, y: 0, width: thumbnail.width, height: thumbnail.height))
        guard let normalized = canvas.makeImage() else { throw ReportLogoError.encoding }
        return normalized
    }
}
