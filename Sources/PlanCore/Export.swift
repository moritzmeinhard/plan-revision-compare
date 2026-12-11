import Darwin
import Foundation

enum SafeExport {
    /// Only a complete report is published. An exclusive rename claims the final name atomically.
    static func write(in directory: URL, render: (URL) throws -> Void) throws -> URL {
        let temporary = directory.appendingPathComponent(".Plan Comparison-\(UUID().uuidString).tmp")
        let descriptor = temporary.withUnsafeFileSystemRepresentation {
            open($0!, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        }
        guard descriptor >= 0 else { throw CompareError.write(errno) }
        close(descriptor)
        defer { try? FileManager.default.removeItem(at: temporary) }
        try render(temporary)
        for occurrence in 1...100_000 {
            let suffix = occurrence == 1 ? "" : " \(occurrence)"
            let target = directory.appendingPathComponent("Plan Comparison\(suffix).pdf")
            let result = temporary.withUnsafeFileSystemRepresentation { from in
                target.withUnsafeFileSystemRepresentation { to in renamex_np(from!, to!, UInt32(RENAME_EXCL)) }
            }
            if result == 0 { return target }
            if errno != EEXIST { throw CompareError.write(errno) }
        }
        throw CompareError.write(EEXIST)
    }
}
