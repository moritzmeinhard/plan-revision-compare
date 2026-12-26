import Darwin
import Foundation

enum SafeExport {
    /// Only a complete report is published. An exclusive rename claims the final name atomically.
    static func write(in directory: URL, render: (URL) throws -> Void) throws -> URL {
        let temporary = directory.appendingPathComponent(".Plan Comparison-\(UUID().uuidString).tmp")
        let descriptor = temporary.withUnsafeFileSystemRepresentation {
            $0.map { open($0, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600) } ?? -1
        }
        guard descriptor >= 0 else { throw CompareError.write(errno) }
        close(descriptor)
        defer { try? FileManager.default.removeItem(at: temporary) }
        try render(temporary)
        return try OutputPublisher.publish(temporary, stem: "Plan Comparison", ext: "pdf")
    }
}
