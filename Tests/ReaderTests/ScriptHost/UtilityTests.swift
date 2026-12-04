import Foundation
import LegadoImport
@testable import LegadoReader

extension ReaderTests {
    static func utilities() throws {
        let value = try ScriptRuntime.evaluate("""
        [java.md5Encode('abc'),java.md5Encode16('abc'),java.hexEncodeToString('中'),
         java.hexDecodeToString('e4b8ad'),java.base64Decode('5Lit\\n5paH'),
         java.timeFormatUTC(0,'yyyy-MM-dd HH:mm:ss',0),java.encodeURIComponent('中 &/'),
         java.strToBytes('中'),java.hexDecodeToByteArray('80ff00'),java.base64DecodeToByteArray('gP8A')]
        """) as! [Any]
        try check(value[0] as? String == "900150983cd24fb0d6963f7d28e17f72" && value[1] as? String == "3cd24fb0d6963f7d", "known MD5 vectors")
        try check(value[2] as? String == "e4b8ad" && value[3] as? String == "中" && value[4] as? String == "中文", "Unicode codecs")
        try check(value[5] as? String == "1970-01-01 00:00:00" && value[6] as? String == "%E4%B8%AD%20%26%2F", "UTC and component encoding")
        try check(value[7] as? [Int] == [-28, -72, -83] && value[8] as? [Int] == [-128, -1, 0] && value[9] as? [Int] == [-128, -1, 0], "Java signed-byte arrays")
        let aes = try ScriptRuntime.evaluate("java.aesBase64DecodeToString('AVUgmf1PdNFAgiKbNJ2C6g==','0123456789abcdef','AES/CBC/PKCS5Padding','abcdef0123456789')")
        try check(aes as? String == "Hello", "AES-CBC fixture produced independently with OpenSSL")
        let key = String(bytes: Array(UInt8(0)...UInt8(15)), encoding: .utf8)!
        let params = String(decoding: try JSONSerialization.data(withJSONObject: [key, "AES/ECB/NoPadding", ""]), as: UTF8.self)
        let decoded = try ScriptUtilities.call("aesBase64Decode", input: Data([0x69,0xc4,0xe0,0xd8,0x6a,0x7b,0x04,0x30,0xd8,0xcd,0xb7,0x80,0x70,0xb4,0xc5,0x5a]).base64EncodedString(), option: params)
        let bytes = try JSONSerialization.jsonObject(with: Data(decoded.utf8)) as! [Int]
        try check(bytes.map { UInt8(truncatingIfNeeded: $0) } == [0x00,0x11,0x22,0x33,0x44,0x55,0x66,0x77,0x88,0x99,0xaa,0xbb,0xcc,0xdd,0xee,0xff], "AES-128 ECB published standard vector")
        for script in ["java.hexDecodeToString('zz')", "java.timeFormat(NaN)"] {
            do { _ = try ScriptRuntime.evaluate(script); throw NSError(domain: "invalid utility input accepted", code: 1) }
            catch ReaderError.unsupported { }
        }
        do { _ = try ScriptRuntime.evaluate("java.aesBase64DecodeToString('AA==','short','AES/CBC/PKCS5Padding','')"); throw NSError(domain: "invalid AES key accepted", code: 1) }
        catch ScriptCryptoError.invalid { }
        let root = try HTMLRules.document("<a href='/book'>书</a>", base: URL(string: "https://fixture.invalid")!)
        try check(HTMLRules.string("@js:java.getElement('a').attr('href')", in: root) == "/book", "single element host")
        print("PASS utility hashes, dates, byte encodings, AES vectors and invalid inputs")
        try check(ScriptRuntime.evaluate("[java.strToBytes('é中','US-ASCII'),java.strToBytes('é中','ISO-8859-1'),java.strToBytes('A','UTF-16'),java.strToBytes('A','UTF-16LE')]") as? [[Int]] == [[63,63],[-23,63],[-2,-1,0,65],[65,0]],
                  "ASCII/Latin1 replacement and Java UTF-16 default byte order with BOM")
        try check(ScriptRuntime.evaluate("[java.bytesToStr([-2,-1,0,65],'UTF-16'),java.bytesToStr([0,65],'UTF-16'),java.bytesToStr([-1,-2,65,0],'UTF-16')]") as? [String] == ["A","A","A"],
                  "UTF-16 decodes either BOM and defaults to big endian without BOM")
        let nativeBOM = try ReaderRequest.decoded(Data([254,255,0,65]), charset: "UTF-16BE")!
        let literalBOM = try ScriptRuntime.evaluate("'\\uFEFFA'") as? String
        let utilityBOM = try ScriptRuntime.evaluate("java.bytesToStr([-2,-1,0,65],'UTF-16BE')") as? String
        let expectedCodes: [UInt32] = [0xfeff,65]
        try check(ScriptRuntime.evaluate("['\\uFEFFA'.charCodeAt(0),java.bytesToStr([-2,-1,0,65],'UTF-16BE').charCodeAt(0)]") as? [Int] == [65279,65279],
                  "JS literals and native utilities preserve the BOM before returning to Swift")
        try check(nativeBOM.unicodeScalars.map(\.value) == expectedCodes && literalBOM?.unicodeScalars.map(\.value) == expectedCodes && utilityBOM?.unicodeScalars.map(\.value) == expectedCodes,
                  "UTF-16BE BOM stages: native=\(nativeBOM.unicodeScalars.map(\.value)); literal=\(literalBOM?.unicodeScalars.map(\.value) ?? []); utility=\(utilityBOM?.unicodeScalars.map(\.value) ?? [])")
        let keyed = try ScriptRuntime.evaluate("({'\\uFEFFkey':'\\uFEFFA',nested:['\\uFEFFB']})") as! [String: Any]
        try check(keyed["\u{feff}key"] as? String == "\u{feff}A" && keyed["nested"] as? [String] == ["\u{feff}B"],
                  "BOM in generated JSON keys and nested values preserves JS data")
        do { _ = try ScriptRuntime.evaluate("var root=[],item=root;for(var i=0;i<513;i++){var next=[];item.push(next);item=next;}root"); throw NSError(domain: "deep JS tree accepted", code: 1) }
        catch ScriptRuntime.ScriptError.tooLarge { }
        try check(ScriptRuntime.evaluate("({name:'unchanged'})", library:"JSON.parse=function(){return{name:'tampered'}};JSON.stringify=function(){return'42'}") as? [String:String] == ["name":"unchanged"],
                  "library replacements cannot change the captured JSON data conversion")
        print("PASS charset BOM roundtrips and bounded JS data conversion")
    }
}
