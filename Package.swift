// swift-tools-version: 5.7
import PackageDescription
import Foundation

let projectRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
#if arch(arm64)
let regexHost = "arm64"
#else
let regexHost = "x86_64"
#endif
func regexLinkFlags(_ target: String) -> [String] {
    let directory = projectRoot.appendingPathComponent(".build/android-regex/\(target)-\(regexHost)").path
    return ["-L", directory, "-L", directory + "/lib", "-lYueduRegex",
            "-licui18n_yuedu", "-licuuc_yuedu", "-licudata_yuedu", "-lc++"]
}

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
        .systemLibrary(name: "CAndroidRegex"),
        .target(name: "LegadoReader", dependencies: ["LegadoImport", "SwiftSoup", "CXPath", "CAndroidRegex"],
                linkerSettings: [
                    .unsafeFlags(regexLinkFlags("mac"), .when(platforms: [.macOS])),
                    .unsafeFlags(regexLinkFlags("ios"), .when(platforms: [.iOS]))
                ]),
        .executableTarget(name: "SourceAudit", dependencies: ["LegadoImport"]),
        .executableTarget(name: "ImportChecks", dependencies: ["LegadoImport"], path: "Tests/LegadoImportTests")
    ]
)
