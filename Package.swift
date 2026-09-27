// swift-tools-version: 5.7
import PackageDescription

let package = Package(
    name: "YueduImport",
    platforms: [.macOS(.v12), .iOS(.v15)],
    products: [
        .library(name: "LegadoImport", targets: ["LegadoImport"]),
        .executable(name: "source-audit", targets: ["SourceAudit"]),
        .executable(name: "import-checks", targets: ["ImportChecks"])
    ],
    targets: [
        .target(name: "LegadoImport"),
        .executableTarget(name: "SourceAudit", dependencies: ["LegadoImport"]),
        .executableTarget(name: "ImportChecks", dependencies: ["LegadoImport"], path: "Tests/LegadoImportTests")
    ]
)
