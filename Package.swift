// swift-tools-version: 5.9
import PackageDescription

#if os(macOS)
let package = Package(
    name: "PlanRevisionCompare",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "PlanWorker", targets: ["PlanWorker"]),
        .executable(name: "PlanSettings", targets: ["PlanSettings"])
    ],
    targets: [
        .target(name: "PlanEngine"),
        .target(name: "PDFiumBridge"),
        .target(name: "PlanCore", dependencies: ["PlanEngine", "PDFiumBridge"], exclude: ["Portable"]),
        .executableTarget(name: "PlanWorker", dependencies: ["PlanCore"]),
        .executableTarget(name: "PlanSettings", dependencies: ["PlanCore"]),
        .testTarget(name: "PlanCoreTests", dependencies: ["PlanCore"])
    ]
)

#else
let package = Package(
    name: "PlanRevisionCompare",
    products: [.executable(name: "PlanPortableWorker", targets: ["PlanPortableWorker"])],
    targets: [
        .target(name: "PlanEngine"),
        .target(name: "PDFiumBridge", linkerSettings: [.linkedLibrary("dl", .when(platforms: [.linux]))]),
        .target(name: "PlanCore", dependencies: ["PlanEngine", "PDFiumBridge"],
            exclude: ["Comparison.swift", "Export.swift", "PDFReport.swift", "PDFSource.swift",
                      "ReportContent.swift", "ReportLogo.swift", "ReportModel.swift", "VisionRegistration.swift"]),
        .executableTarget(name: "PlanPortableWorker", dependencies: ["PlanCore"])
    ]
)
#endif
