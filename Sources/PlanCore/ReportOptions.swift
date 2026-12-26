import Foundation

enum TextReview {
    case off, geometry, full
    static let warning = "Geometry review only. PDF text may include dimensions, safety notes, legends and revision numbers. Scans and outlined letters are compared."
    var evidence: [String] {
        switch self {
        case .off: return []
        case .geometry: return ["PDF text omitted"]
        case .full: return ["Full comparison: text not separated"]
        }
    }
}

public struct ReportOptions: Codable, Equatable {
    public var overview: Bool
    public var overlay: Bool
    public var excerpts: Bool
    public var differencesOnly: Bool
    public var fullSheets: Bool
    public var exceptionSheets: Bool
    public var includeUnchanged: Bool
    public var ignorePDFText = false
    public var exportFindingsCSV = false
    public var exportMarkupCopy = false
    public var companyName = ""
    public var reportFooterText = ""

    public static let companyNameLimit = 60
    public static let reportFooterTextLimit = 120

    /// A report footer occupies one line. Normalize pasted line breaks and control
    /// characters so settings cannot interfere with either renderer's layout.
    static func brandingField(_ value: String, limit: Int) -> String {
        let cleaned = value.unicodeScalars.prefix(4096).map { scalar in
            scalar.properties.isWhitespace || CharacterSet.controlCharacters.contains(scalar)
                ? " " : String(scalar)
        }.joined()
        let oneLine = cleaned.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(oneLine.prefix(limit)).trimmingCharacters(in: .whitespaces)
    }

    var reportBrandingLine: String {
        [
            Self.brandingField(companyName, limit: Self.companyNameLimit),
            Self.brandingField(reportFooterText, limit: Self.reportFooterTextLimit)
        ].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    public var hasViews: Bool {
        overview || overlay || excerpts || differencesOnly || fullSheets || exceptionSheets
    }

    public static var defaultIncludeUnchanged: Bool {
        #if canImport(PDFKit) && !PORTABLE_WORKER
        true
        #else
        false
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
        case overview, overlay, excerpts, differencesOnly, fullSheets, exceptionSheets, includeUnchanged, ignorePDFText, exportFindingsCSV
        case companyName, reportFooterText, exportMarkupCopy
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
        ignorePDFText = (try? values.decode(Bool.self, forKey: .ignorePDFText)) ?? false
        exportFindingsCSV = (try? values.decode(Bool.self, forKey: .exportFindingsCSV)) ?? false
        exportMarkupCopy = (try? values.decode(Bool.self, forKey: .exportMarkupCopy)) ?? false
        companyName = Self.brandingField((try? values.decode(String.self, forKey: .companyName)) ?? "",
                                         limit: Self.companyNameLimit)
        reportFooterText = Self.brandingField((try? values.decode(String.self, forKey: .reportFooterText)) ?? "",
                                              limit: Self.reportFooterTextLimit)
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
            let attrs = try FileManager.default.attributesOfItem(atPath: optionsFile.path)
            let limit = 1_048_576
            guard attrs[.type] as? FileAttributeType == .typeRegular,
                  let size = attrs[.size] as? NSNumber, size.uint64Value <= limit else {
                throw CompareError.settings
            }
            let handle = try FileHandle(forReadingFrom: optionsFile)
            defer { try? handle.close() }
            guard let data = try handle.read(upToCount: limit + 1), data.count == size.intValue else {
                throw CompareError.settings
            }
            return try JSONDecoder().decode(ReportOptions.self, from: data)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return .init()
        } catch {
            throw CompareError.settings
        }
    }

    public func saveOptions(_ options: ReportOptions) throws {
        var normalized = options
        normalized.companyName = ReportOptions.brandingField(options.companyName, limit: ReportOptions.companyNameLimit)
        normalized.reportFooterText = ReportOptions.brandingField(options.reportFooterText, limit: ReportOptions.reportFooterTextLimit)
        try write(JSONEncoder().encode(normalized), to: optionsFile)
    }

    func write(_ data: Data, to file: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try data.write(to: file, options: .atomic)
    }
}
