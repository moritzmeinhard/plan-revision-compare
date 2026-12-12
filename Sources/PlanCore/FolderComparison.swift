import Foundation

enum FolderComparison {
    static func run(paths: [String], compare: (PlanSelection) throws -> URL) throws -> URL {
        guard paths.count == 2 else { throw CompareError.selectionCount }
        let folders = paths.map { URL(fileURLWithPath: $0).standardizedFileURL }.sorted { $0.path < $1.path }
        let directories = folders.filter {
            var directory: ObjCBool = false
            return FileManager.default.fileExists(atPath: $0.path, isDirectory: &directory) && directory.boolValue
        }
        if directories.isEmpty { return try compare(PlanSelection(paths: paths)) }
        guard directories.count == 2 else { throw CompareError.mixedSelection }
        let parent = folders[0].deletingLastPathComponent()
        guard parent == folders[1].deletingLastPathComponent() else { throw CompareError.sameFolder }
        guard folders[0] != folders[1] else { throw CompareError.repeatedFile }
        let sets = try folders.map(files)
        guard sets.allSatisfy({ !$0.isEmpty }) else { throw CompareError.emptyFolder }
        let output = try reserve(parent)
        let index = output.appendingPathComponent("Index.html")
        let keys = Set(sets[0].keys).union(sets[1].keys).sorted()
        var html = """
        <!doctype html><html lang="en"><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'">
        <title>Folder comparison</title><style>
        body{font:15px Arial,sans-serif;margin:4%;color:#202124}
        table{width:100%;border-collapse:collapse;table-layout:fixed}
        th,td{text-align:left;padding:10px;border-bottom:1px solid #ccc;overflow-wrap:anywhere}
        </style><h1>Folder comparison</h1>
        <p>Top-level PDFs only. File A and File B identify the folders. Revision order is unknown.</p>
        <table><thead><tr><th>File A · \(escape(folders[0].lastPathComponent))</th>
        <th>File B · \(escape(folders[1].lastPathComponent))</th><th>Result</th></tr></thead><tbody>
        """
        for (index, key) in keys.enumerated() {
            let left = sets[0][key] ?? [], right = sets[1][key] ?? []
            let status: String
            if left.count > 1 || right.count > 1 {
                status = "Ambiguous file names"
            } else if let a = left.first, let b = right.first {
                let name = String(format: "Pair-%04d", index + 1)
                let pair = output.appendingPathComponent(name, isDirectory: true)
                do {
                    try FileManager.default.createDirectory(at: pair, withIntermediateDirectories: false)
                    let report = try compare(PlanSelection(folderA: a, folderB: b, output: pair))
                    let link = report.lastPathComponent.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)!
                    status = "<a href=\"\(name)/\(link)\">Compared · Open report</a>"
                } catch {
                    status = escape(CompareError.diagnostic(for: error))
                }
            } else {
                status = left.isEmpty ? "Only in B" : "Only in A"
            }
            func cell(_ files: [URL]) -> String {
                files.map { escape($0.lastPathComponent) }.joined(separator: "<br>")
            }
            html += "<tr><td>\(cell(left))</td><td>\(cell(right))</td><td>\(status)</td></tr>"
        }
        try Data((html + "</tbody></table></html>").utf8).write(to: index, options: .withoutOverwriting)
        return index
    }

    private static func files(_ folder: URL) throws -> [String: [URL]] {
        let properties = try folder.resourceValues(forKeys: [.isSymbolicLinkKey, .isPackageKey])
        guard properties.isSymbolicLink != true, properties.isPackage != true else { throw CompareError.inputType }
        let urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                              options: [.skipsHiddenFiles])
        let files = try urls.filter {
            guard $0.pathExtension.lowercased() == "pdf" else { return false }
            let info = try $0.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            return info.isRegularFile == true && info.isSymbolicLink != true
        }
        return Dictionary(grouping: files.sorted { $0.path < $1.path }) { file in
            let stem = file.deletingPathExtension().lastPathComponent.lowercased()
            let suffix = #/^(.+?)[ _.-]+(?:revision|rev)[ _.-]*(?:[0-9]{1,6}|[a-z])$/#
            return stem.wholeMatch(of: suffix).map { String($0.1) } ?? stem
        }
    }

    private static func reserve(_ parent: URL) throws -> URL {
        for number in 1...10000 {
            let suffix = number == 1 ? "" : " \(number)"
            let folder = parent.appendingPathComponent("Folder Comparison" + suffix, isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
                return folder
            } catch {
                if !FileManager.default.fileExists(atPath: folder.path) { throw error }
            }
        }
        throw CompareError.report
    }

    private static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
