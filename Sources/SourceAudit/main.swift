import Foundation
import LegadoImport

do {
    let args = Array(CommandLine.arguments.dropFirst())
    guard args.count == 2, ["catalog", "pack"].contains(args[0]) else {
        FileHandle.standardError.write(Data("Usage: source-audit <catalog|pack> <local-file>\n".utf8))
        exit(2)
    }
    let url = URL(fileURLWithPath: args[1])
    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
    guard size <= SourcePack.maximumBytes else { throw SourceImportError.tooLarge }
    let data = try Data(contentsOf: url)
    let report: [String: Any]
    if args[0] == "catalog" {
        guard let html = String(data: data, encoding: .utf8) else { throw SourceImportError.invalidJSON }
        let entries = SourceCatalog.entries(in: html)
        // Do not print full URLs: user-provided addresses may contain tokens.
        report = ["bookSourceGroups": entries.count, "names": entries.map(\.name)]
    } else {
        let pack = try SourcePack.decode(data)
        let api = try NSRegularExpression(pattern: #"\bjava\.([A-Za-z_$][\w$]*)\s*\("#)
        var counts: [String: Int] = [:]
        for source in pack.sources {
            let encoded = try source.encoded()
            let decoded = try SourcePack.decode(encoded)
            guard let roundTrip = decoded.sources.first,
                  NSDictionary(dictionary: source.fields).isEqual(to: roundTrip.fields) else {
                throw SourceImportError.invalidJSON
            }
            let text = String(data: encoded, encoding: .utf8)!
            let ns = text as NSString
            let names = Set(api.matches(in: text, range: NSRange(location: 0, length: ns.length))
                .map { ns.substring(with: $0.range(at: 1)) })
            for name in names { counts[name, default: 0] += 1 }
        }
        report = ["inputCount": pack.inputCount, "uniqueAccepted": pack.sources.count,
                  "duplicates": pack.duplicateCount,
                  "rejectedPositions": pack.rejected.map(\.position),
                  "javaReferencesInUniqueSources": counts,
                  "acceptedFieldsRoundTripValidated": true,
                  "runtimeValidated": false]
    }
    let output = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
    FileHandle.standardOutput.write(output)
    FileHandle.standardOutput.write(Data("\n".utf8))
} catch {
    FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
    exit(1)
}
