// swift-tools-version: 5.7
import PackageDescription

let package = Package(
    name: "YueduImport",
    platforms: [.macOS(.v13), .iOS(.v16)],
    products: [
        .library(name: "LegadoImport", targets: ["LegadoImport"]),
        .library(name: "LegadoReader", targets: ["LegadoReader"]),
        .executable(name: "source-audit", targets: ["SourceAudit"]),
        .executable(name: "import-checks", targets: ["ImportChecks"])
    ],
    targets: [
        .target(name: "LegadoImport"),
        .target(name: "SwiftSoup", path: "Vendor/SwiftSoup/Sources"),
        .systemLibrary(name: "CXPath", pkgConfig: "libxml-2.0"),
        .target(name: "LegadoReader", dependencies: ["LegadoImport", "SwiftSoup", "CXPath"]),
        .executableTarget(name: "SourceAudit", dependencies: ["LegadoImport"]),
        .executableTarget(name: "ImportChecks", dependencies: ["LegadoImport"], path: "Tests/LegadoImportTests")
    ]
)
