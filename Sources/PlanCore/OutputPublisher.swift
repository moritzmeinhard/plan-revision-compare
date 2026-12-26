import Foundation
#if os(Windows)
import PDFiumBridge
import WinSDK
#elseif canImport(Darwin)
import Darwin
#endif

/// Publish a completed file on its own volume. Never test for existence
/// before claiming a name: other workers may be exporting at the same time.
enum OutputPublisher {
    static func publish(_ temporary: URL, stem: String, ext: String) throws -> URL {
        let folder = temporary.deletingLastPathComponent()
        for occurrence in 1...100_000 {
            let suffix = occurrence == 1 ? "" : " \(occurrence)"
            let target = folder.appendingPathComponent(stem + suffix + "." + ext)
            #if os(Windows)
            let result = temporary.withUnsafeFileSystemRepresentation { source in
                target.withUnsafeFileSystemRepresentation { destination -> UInt32 in
                    guard let source, let destination else { return UInt32(ERROR_INVALID_NAME) }
                    return prc_publish(source, destination)
                }
            }
            switch result {
            case UInt32(ERROR_SUCCESS): return target
            case UInt32(ERROR_ALREADY_EXISTS), UInt32(ERROR_FILE_EXISTS): continue
            default: throw CompareError.publish(windowsError: result)
            }
            #elseif canImport(Darwin)
            let code = temporary.withUnsafeFileSystemRepresentation { source in
                target.withUnsafeFileSystemRepresentation { destination -> Int32 in
                    guard let source, let destination else { return EINVAL }
                    return renamex_np(source, destination, UInt32(RENAME_EXCL)) == 0 ? 0 : errno
                }
            }
            if code == 0 { return target }
            if code != EEXIST { throw CompareError.write(code) }
            #else
            do { try FileManager.default.linkItem(at: temporary, to: target); return target }
            catch let error as CocoaError where error.code == .fileWriteFileExists { continue }
            #endif
        }
        throw CompareError.report
    }

    @discardableResult
    static func write(_ data: Data, in folder: URL, stem: String, ext: String,
                      validate: (URL) throws -> Void = { _ in }) throws -> URL {
        let temporary = folder.appendingPathComponent(".Plan Output-\(UUID().uuidString).tmp")
        try data.write(to: temporary, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: temporary) }
        #if canImport(Darwin)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)
        #endif
        try validate(temporary)
        return try publish(temporary, stem: stem, ext: ext)
    }
}
