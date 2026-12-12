import Darwin
import Foundation
import PlanCore

do {
    let args = Array(CommandLine.arguments.dropFirst())
    if try !AlignmentCommand.execute(args, preview: PlanComparison.preview, repair: PlanComparison.repair) {
        print(try PlanComparison.run(paths: args).path)
    }
} catch {
    let message = CompareError.diagnostic(for: error)
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}
