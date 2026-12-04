import Foundation
import LegadoImport
import LegadoReader

/// Explicit opt-in live check. Uses exactly the same checker as the device UI.
@main
struct ReaderProbe {
    static func main() async {
        do {
            if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--audit" {
                let sources = try SourcePack.decode(Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[2]))).sources
                var affected = 0, kinds: [String: Int] = [:], fields: [String: Int] = [:]
                for source in sources {
                    let issues = SourceCompatibility.inspect(source)
                    if !issues.isEmpty { affected += 1 }
                    for issue in issues { kinds[issue.kind.rawValue, default: 0] += 1; fields[issue.field, default: 0] += 1 }
                }
                let data = try JSONSerialization.data(withJSONObject: ["sources": sources.count, "sourcesWithFindings": affected,
                    "issuesByKind": kinds, "issuesByField": fields, "runtimeValidated": false], options: [.sortedKeys])
                print(String(decoding: data, as: UTF8.self)); return
            }
            guard CommandLine.arguments.count == 4 else {
                print("Usage: reader-probe <source-pack-url> <exact-source-name[@hostname] or source:exact-source-id> <search-keyword> | --audit <local-pack>")
                exit(2)
            }
            let data = try await SourceDownload.fetch(CommandLine.arguments[1])
            let sources = try SourcePack.decode(data).sources
            let findings = sources.map { SourceCompatibility.inspect($0) }
            print("Static corpus: \(sources.count) sources; \(findings.filter { !$0.isEmpty }.count) with findings; runtimeValidated=false")
            var kinds: [String: Int] = [:]
            for issue in findings.flatMap({ $0 }) { kinds[issue.kind.rawValue, default: 0] += 1 }
            print("Static finding counts: configuration=\(kinds["configuration", default: 0]), unsupported=\(kinds["unsupported", default: 0]), review=\(kinds["review", default: 0])")
            let selector = CommandLine.arguments[2]
            let byIdentity = selector.hasPrefix("source:")
            var matches = sources.filter { byIdentity ? $0.sourceURL == String(selector.dropFirst(7)) : $0.name == selector }
            if !byIdentity, matches.count != 1, let separator = selector.lastIndex(of: "@") {
                let name = String(selector[..<separator]), host = String(selector[selector.index(after: separator)...])
                matches = sources.filter { $0.name == name && URL(string: $0.sourceURL)?.host == host }
            }
            guard matches.count == 1 else { throw ReaderError.configuration("指定书源名称缺失或不唯一，请先确认源标识") }
            let report = await SourceValidator.check(matches[0], keyword: CommandLine.arguments[3], expectedTitle: CommandLine.arguments[3])
            print("Result: \(report.outcome.rawValue); stage: \(report.stage)")
            for observation in report.observations { print("\(observation.stage): \(observation.detail)") }
            print("Static findings: \(report.issues.count); runtime check engine: \(report.engineRevision)")
            guard report.outcome == .samplePassed else { exit(1) }
            print("PASS live search-to-content probe (sample only)")
        } catch {
            if error is URLError { print("Live probe network request failed") }
            else { print(String(error.localizedDescription.prefix(400))) }
            exit(1)
        }
    }
}
