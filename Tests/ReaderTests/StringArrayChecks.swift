import Foundation

enum StringArrayChecks {
    static func run(_ evaluate: (String) throws -> Any?) throws {
        let cases = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: "Tests/ReaderTests/StringArrayReferenceCases.json"))) as! [[String: Any]]
        for item in cases {
            let actual = try JSONSerialization.data(withJSONObject: evaluate(item["code"] as! String) ?? NSNull(), options: [.fragmentsAllowed, .sortedKeys])
            let expected = try JSONSerialization.data(withJSONObject: item["androidExpected"] ?? item["expected"]!, options: [.fragmentsAllowed, .sortedKeys])
            guard actual == expected else { throw NSError(domain: "StringArrayChecks: " + (item["id"] as! String) + " actual=" + String(decoding: actual, as: UTF8.self) + " expected=" + String(decoding: expected, as: UTF8.self), code: 1) }
        }
        let capacity = try evaluate("""
        (function(){
          var S=Packages.java.lang.String,s=S('x'.repeat(1048576)),arrays=[];
          for(var i=0;i<16;i++)arrays.push(s.toCharArray());
          arrays[0][1048575]=65535;
          return [arrays.length,arrays[0].length,arrays[0][1048575],arrays[15][1048575],s.charAt(1048575),Object.getOwnPropertyDescriptor(arrays[0],'1048575').value];
        })()
        """)
        let actual = try JSONSerialization.data(withJSONObject: capacity ?? NSNull(), options: [.fragmentsAllowed])
        let expected = try JSONSerialization.data(withJSONObject: [16,1048576,65535,120,120,65535])
        guard actual == expected else { throw NSError(domain: "StringArrayChecks: capacity boundary or independent snapshots", code: 1) }
    }
}
