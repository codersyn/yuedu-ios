import Foundation
#if canImport(LegadoImport)
import LegadoImport
#endif

/// Explicit host inventory against the fixed historical Legado contract.
/// It describes implemented names, not complete signature or behavior equivalence.
enum ScriptCapabilities {
    static let extensionSupported: Set<String> = [
        "getCookie", "ajax", "ajaxAll", "connect", "head", "post", "startBrowserAwait", "toast", "longToast", "log",
        "encodeURI", "encodeURIComponent", "timeFormatUTC", "base64Decode", "base64Encode", "md5Encode", "md5Encode16",
        "hexEncodeToString", "hexDecodeToString", "hexDecodeToByteArray", "base64DecodeToByteArray", "strToBytes",
        "bytesToStr", "timeFormat", "randomUUID", "aesBase64Decode", "aesBase64DecodeToString", "webView", "webViewGetOverrideUrl", "getWebViewUA",
        "digestHex", "digestBase64Str", "HMacHex", "HMacBase64"
    ]
    static let cryptoUnavailable: Set<String> = [
        "createSymmetricCrypto", "createAsymmetricCrypto", "createSign", "aesDecodeToByteArray", "aesDecodeToString",
        "aesDecodeArgsBase64Str", "aesBase64DecodeToByteArray", "aesEncodeToByteArray", "aesEncodeToString",
        "aesEncodeToBase64ByteArray", "aesEncodeToBase64String", "aesEncodeArgsBase64Str", "desDecodeToString",
        "desBase64DecodeToString", "desEncodeToString", "desEncodeToBase64String", "tripleDESDecodeStr",
        "tripleDESDecodeArgsBase64Str", "tripleDESEncodeBase64Str", "tripleDESEncodeArgsBase64Str"
    ]
    static let extensionUnavailable: Set<String> = Set([
        "webViewGetSource", "startBrowser", "getVerificationCode", "importScript", "cacheFile", "downloadFile", "htmlFormat",
        "t2s", "s2t", "getFile", "readFile", "readTxtFile", "deleteFile", "unzipFile", "un7zFile", "unrarFile",
        "unArchiveFile", "getTxtInFolder", "getZipStringContent", "getRarStringContent", "get7zStringContent", "getZipByteArrayContent",
        "getRarByteArrayContent", "get7zByteArrayContent", "queryBase64TTF", "queryTTF", "replaceFont", "toNumChapter", "toURL",
        "logType", "androidId", "openUrl", "createSymmetricCrypto", "createAsymmetricCrypto",
        "rsaEncode", "rsaDecode", "aesEncode", "aesDecode", "desEncode", "desDecode"
    ]).union(cryptoUnavailable)
    static let javaSupported: Set<String> = [
        "getCookie", "get", "put", "ajax", "ajaxAll", "connect", "head", "post", "setContent", "getString", "getStringList",
        "getElements", "getElement", "startBrowserAwait", "toast", "encodeURI", "encodeURIComponent",
        "timeFormatUTC", "base64Decode", "base64Encode", "md5Encode", "md5Encode16", "hexEncodeToString",
        "hexDecodeToString", "hexDecodeToByteArray", "base64DecodeToByteArray", "strToBytes", "timeFormat",
        "randomUUID", "aesBase64Decode", "aesBase64DecodeToString", "bytesToStr", "log", "longToast", "getSource", "webView", "webViewGetOverrideUrl", "getWebViewUA",
        "digestHex", "digestBase64Str", "HMacHex", "HMacBase64"
    ]
    static let unavailable: [String: Set<String>] = [
        "source": extensionUnavailable,
        "java": Set(["webViewGetSource", "startBrowser",
            "getVerificationCode", "importScript", "cacheFile", "downloadFile", "htmlFormat",
            "t2s", "s2t", "getFile", "readFile", "readTxtFile", "deleteFile", "unzipFile",
            "un7zFile", "unrarFile", "unArchiveFile", "getTxtInFolder", "getZipStringContent", "getRarStringContent",
            "get7zStringContent", "getZipByteArrayContent", "getRarByteArrayContent", "get7zByteArrayContent",
            "queryBase64TTF", "queryTTF", "replaceFont", "toNumChapter", "toURL", "logType",
            "androidId", "openUrl", "reGetBook", "refreshTocUrl", "initUrl", "getHeaderMap", "getStrResponse",
            "getResponse", "createSymmetricCrypto", "createAsymmetricCrypto",
            "rsaEncode", "rsaDecode", "aesEncode", "aesDecode", "desEncode", "desDecode"]).union(cryptoUnavailable),
        "book": ["getReadConfig", "getReverseToc"]
    ]
    static let otherSupported: [String: Set<String>] = [
        "source": Set(["getKey", "getTag", "getSource", "get", "put", "setVariable", "getVariable", "getHeaderMap",
                   "getLoginHeader", "getLoginHeaderMap", "putLoginHeader", "removeLoginHeader", "getLoginInfo",
                   "getLoginInfoMap", "putLoginInfo", "removeLoginInfo", "login"]).union(extensionSupported),
        "book": ["get", "put", "getVariable", "putVariable"],
        "chapter": ["getVariable", "putVariable"],
        "cache": ["get", "put", "delete", "getInt", "getLong", "getDouble", "getFloat", "getByteArray",
                  "getFile", "putFile", "deleteFile", "getMemory", "getFromMemory", "putMemory", "deleteMemory"],
        "cookie": ["get", "getCookie", "getKey", "set", "setCookie", "replaceCookie", "remove", "removeCookie"]
    ]

    static func calls(in code: String) -> [String] {
        // Ignore quoted strings and comments. Dynamic property access/eval is not proved by this pass.
        let chars = Array(code); var clean = ""; var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "'" || c == "\"" || c == "`" {
                let quote = c; clean.append(" "); i += 1
                while i < chars.count {
                    if chars[i] == "\\" { i += 2; continue }
                    if chars[i] == quote { i += 1; break }
                    i += 1
                }
            } else if c == "/", i + 1 < chars.count, chars[i + 1] == "/" {
                i += 2; while i < chars.count, chars[i] != "\n" { i += 1 }; clean.append(" ")
            } else if c == "/", i + 1 < chars.count, chars[i + 1] == "*" {
                i += 2
                while i + 1 < chars.count, !(chars[i] == "*" && chars[i + 1] == "/") { i += 1 }
                i = min(chars.count, i + 2); clean.append(" ")
            } else { clean.append(c); i += 1 }
        }
        let pattern = #"\b(java|source|book|chapter|cookie|cache)\s*\.\s*([A-Za-z_$][A-Za-z0-9_$]*)\s*\("#
        let regex = try! NSRegularExpression(pattern: pattern)
        let ns = clean as NSString
        return Array(Set(regex.matches(in: clean, range: NSRange(clean.startIndex..., in: clean)).map {
            ns.substring(with: $0.range(at: 1)) + "." + ns.substring(with: $0.range(at: 2))
        })).sorted()
    }

}
