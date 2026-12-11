import Foundation
import PlanCore
#if os(Windows)
import WinSDK
#endif

var arguments = Array(CommandLine.arguments.dropFirst())
#if os(Windows)
let explorer = arguments.first == "--explorer"
if explorer { arguments.removeFirst() }
#endif
do {
    let output = try PortableComparison.run(arguments)
    print(output.path)
} catch {
    let message = CompareError.diagnostic(for: error)
    #if os(Windows)
    if explorer {
        let caption = Array("Plan Revision Compare".utf16) + [0]
        let wide = Array(message.utf16) + [0]
        wide.withUnsafeBufferPointer { content in
            caption.withUnsafeBufferPointer { title in
                _ = MessageBoxW(nil, content.baseAddress, title.baseAddress, UINT(MB_OK | MB_ICONERROR))
            }
        }
    }
    #endif
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}
