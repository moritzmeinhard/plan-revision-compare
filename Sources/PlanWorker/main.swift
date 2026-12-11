import Darwin
import Foundation
import PlanCore

do {
    let output = try PlanComparison.run(paths: Array(CommandLine.arguments.dropFirst()))
    print(output.path)
} catch {
    let message = CompareError.diagnostic(for: error)
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}
