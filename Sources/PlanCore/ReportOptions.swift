import Foundation

public struct ReportOptions: Codable, Equatable {
    public var overview: Bool
    public var overlay: Bool
    public var excerpts: Bool
    public var differencesOnly: Bool
    public var fullSheets: Bool
    public var exceptionSheets: Bool
    public var includeUnchanged: Bool

    public var hasViews: Bool {
        overview || overlay || excerpts || differencesOnly || fullSheets || exceptionSheets
    }

    public static var defaultIncludeUnchanged: Bool {
        #if canImport(PDFiumBridge)
        false
        #else
        true
        #endif
    }

    public init(overview: Bool = true, overlay: Bool = true, excerpts: Bool = true,
                differencesOnly: Bool = false, fullSheets: Bool = false, exceptionSheets: Bool = true,
                includeUnchanged: Bool = ReportOptions.defaultIncludeUnchanged) {
        self.overview = overview
        self.overlay = overlay
        self.excerpts = excerpts
        self.differencesOnly = differencesOnly
        self.fullSheets = fullSheets
        self.exceptionSheets = exceptionSheets
        self.includeUnchanged = includeUnchanged
    }

    private enum CodingKeys: String, CodingKey {
        case overview, overlay, excerpts, differencesOnly, fullSheets, exceptionSheets, includeUnchanged
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = ReportOptions()
        self.init(
            overview: try values.decodeIfPresent(Bool.self, forKey: .overview) ?? defaults.overview,
            overlay: try values.decodeIfPresent(Bool.self, forKey: .overlay) ?? defaults.overlay,
            excerpts: try values.decodeIfPresent(Bool.self, forKey: .excerpts) ?? defaults.excerpts,
            differencesOnly: try values.decodeIfPresent(Bool.self, forKey: .differencesOnly) ?? defaults.differencesOnly,
            fullSheets: try values.decodeIfPresent(Bool.self, forKey: .fullSheets) ?? defaults.fullSheets,
            exceptionSheets: try values.decodeIfPresent(Bool.self, forKey: .exceptionSheets) ?? defaults.exceptionSheets,
            includeUnchanged: try values.decodeIfPresent(Bool.self, forKey: .includeUnchanged) ?? defaults.includeUnchanged
        )
    }
}

public struct ReportSettingsStore {
    let directory: URL

    public static var current: Self {
        // The test harness sets this for both the app and worker.
        if let location = ProcessInfo.processInfo.environment["PLAN_COMPARE_EN_SETTINGS_DIRECTORY"],
           location.hasPrefix("/") {
            return Self(directory: URL(fileURLWithPath: location, isDirectory: true))
        }
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Plan Revision Compare EN", isDirectory: true)
        return Self(directory: base)
    }

    public init(directory: URL) {
        self.directory = directory
    }

    private var optionsFile: URL { directory.appendingPathComponent("Report.json") }

    public func loadOptions() throws -> ReportOptions {
        do {
            return try JSONDecoder().decode(ReportOptions.self, from: Data(contentsOf: optionsFile))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return .init()
        } catch {
            throw CompareError.settings
        }
    }

    public func saveOptions(_ options: ReportOptions) throws {
        try write(JSONEncoder().encode(options), to: optionsFile)
    }

    func write(_ data: Data, to file: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try data.write(to: file, options: .atomic)
    }
}
