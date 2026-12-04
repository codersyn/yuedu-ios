// swift-tools-version: 5.7
import PackageDescription

let package = Package(
    name: "Yuedu",
    platforms: [.macOS(.v13), .iOS(.v16)],
    products: [
        .library(name: "LegadoImport", targets: ["LegadoImport"]),
        .library(name: "LegadoReader", targets: ["LegadoReader"]),
        .library(name: "YueduCore", targets: ["YueduCore"]),
        .executable(name: "source-audit", targets: ["SourceAudit"]),
        .executable(name: "reader-probe", targets: ["ReaderProbe"]),
        .executable(name: "import-checks", targets: ["ImportChecks"])
    ],
    targets: [
        .target(name: "LegadoImport"),
        .target(name: "SwiftSoup", path: "Vendor/SwiftSoup/Sources"),
        .systemLibrary(name: "CXPath", pkgConfig: "libxml-2.0"),
        .target(name: "LegadoReader", dependencies: ["LegadoImport", "SwiftSoup", "CXPath"]),
        .target(name: "YueduCore", dependencies: ["LegadoImport", "LegadoReader"]),
        .executableTarget(name: "SourceAudit", dependencies: ["LegadoImport"]),
        .executableTarget(name: "ReaderProbe", dependencies: ["LegadoImport", "LegadoReader"]),
        .executableTarget(name: "ImportChecks", dependencies: ["LegadoImport"], path: "Tests/LegadoImportTests")
    ]
)
