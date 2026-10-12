import Foundation
import CryptoKit

enum StringNormalizationChecks {
    static func run(_ evaluate: (String) throws -> Any?) throws {
        let directory = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let rows = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("NormalizationObjectCases.json"))) as! [[String: Any]]
        let profile = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("NormalizationReaderWrapped.json"))) as! [[String: Any]]
        guard rows.count == 76, profile.count == rows.count,
              zip(rows, profile).allSatisfy({ $0.0["id"] as? String == $0.1["id"] as? String }) else {
            throw NSError(domain: "Normalization fixture coverage or identities changed", code: 1)
        }
        for (row, output) in zip(rows, profile) {
            let original = output["output"] as! [String: Any]
            guard original["accepted"] as? Bool == true else { throw NSError(domain: "Uncaught original normalization fixture", code: 1) }
            let actual = try JSONSerialization.data(withJSONObject: evaluate(row["code"] as! String) ?? NSNull(), options: [.fragmentsAllowed, .sortedKeys])
            let expected = try JSONSerialization.data(withJSONObject: original["value"] ?? NSNull(), options: [.fragmentsAllowed, .sortedKeys])
            guard actual == expected else { throw NSError(domain: "Normalization " + (row["id"] as! String) + ": " + String(decoding: actual, as: UTF8.self), code: 1) }
        }
        print("PASS 76 original reader normalization conversions, errors, metadata and getter effects")
        let lock = try JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("NormalizationReference.lock.json"))) as! [String: Any]
        let metadata = lock["data"] as! [String: Any]
        let data = try Data(contentsOf: directory.appendingPathComponent(metadata["file"] as! String))
        guard data.count == metadata["size"] as? Int,
              SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == metadata["sha256"] as? String else {
            throw NSError(domain: "Official normalization dataset changed", code: 1)
        }
        var cases: [[[UInt16]]] = []
        for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
            let body = line.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0]
            if body.hasPrefix("@") || !body.contains(";") { continue }
            let columns = body.split(separator: ";", omittingEmptySubsequences: false)
            guard columns.count >= 5 else { throw NSError(domain: "Official normalization columns", code: 1) }
            var row: [[UInt16]] = []
            for column in columns.prefix(5) {
                var units: [UInt16] = []
                for token in column.split(whereSeparator: { $0.isWhitespace }) {
                    guard let scalar = UInt32(token, radix: 16), scalar <= 0x10ffff else { throw NSError(domain: "Official normalization scalar", code: 1) }
                    if scalar <= 0xffff { units.append(UInt16(scalar)) }
                    else { units.append(UInt16(0xd800 + ((scalar - 0x10000) >> 10))); units.append(UInt16(0xdc00 + ((scalar - 0x10000) & 1023))) }
                }
                row.append(units)
            }
            cases.append(row)
        }
        guard cases.count == 19965 else { throw NSError(domain: "Official normalization row count", code: 1) }
        for offset in stride(from: 0, to: cases.count, by: 64) {
            let batch = Array(cases[offset..<min(cases.count, offset + 64)])
            let encoded = String(decoding: try JSONSerialization.data(withJSONObject: batch), as: UTF8.self)
            let code = """
            var rows=\(encoded),forms=['NFC','NFD','NFKC','NFKD'];
            rows.map(function(columns){var output=[];for(var f=0;f<4;f++)for(var c=0;c<5;c++){
              var text=String.fromCharCode.apply(null,columns[c]).normalize(forms[f]),units=[];
              for(var i=0;i<text.length;i++)units.push(text.charCodeAt(i));output.push(units);
            }return output;});
            """
            var expected: [[[UInt16]]] = []
            for row in batch {
                var operations: [[UInt16]] = []
                for form in 0..<4 { for column in 0..<5 {
                    let target = form == 0 ? (column < 3 ? 1 : 3) : form == 1 ? (column < 3 ? 2 : 4) : form == 2 ? 3 : 4
                    operations.append(row[target])
                } }
                expected.append(operations)
            }
            let actualJSON = try JSONSerialization.data(withJSONObject: evaluate(code) ?? NSNull(), options: [.sortedKeys])
            let expectedJSON = try JSONSerialization.data(withJSONObject: expected, options: [.sortedKeys])
            guard actualJSON == expectedJSON else { throw NSError(domain: "JSC normalization official batch at row \(offset)", code: 1) }
        }
        print("PASS JSC raw UTF-16 normalization for 19965 Unicode 16 rows and 399300 conformance operations")
    }
}
