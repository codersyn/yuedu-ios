import Foundation

/// The pinned HtmlFormatter.formatKeepImg used by JsExtensions.htmlFormat (null URL base).
enum ReaderHTMLFormat {
    static let maximumBytes = 2 * 1024 * 1024
    private static let maximumOutput = 8 * 1024 * 1024
    private static let maximumMatches = 16384
    // Java Pattern's default \s and \d are ASCII; ICU's defaults are not.
    private static let space = #"[\x09-\x0d\x20]"#
    private static let formatting: [(NSRegularExpression, String)] = [
        (#"(&nbsp;)+"#, " "), (#"(&ensp;|&emsp;)"#, " "),
        (#"(&thinsp;|&zwnj;|&zwj;|\u2009|\u200C|\u200D)"#, ""),
        (#"</?(?:div|p|br|hr|h[0-9]|article|dd|dl)[^>]*>"#, "\n"),
        (#"<!--[^>]*-->"#, ""), (#"</?(?!img)[a-zA-Z]+(?=[ >])[^<>]*>"#, ""),
        (space + #"*\n+"# + space + "*", "\n　　"),
        ("^[\\n\\x09-\\x0d\\x20]+", "　　"), ("[\\n\\x09-\\x0d\\x20]+$", "")
    ].map { (try! NSRegularExpression(pattern: $0.0), $0.1) }
    // Explicit ASCII case folding matches Java CASE_INSENSITIVE without UNICODE_CASE.
    private static let image: NSRegularExpression = {
        let tag = "<[iI][mM][gG][^>]*" + space
        let src = "[sS][rR][cC]" + space + "*=" + space + "*"
        let data = "[dD][aA][tT][aA]-"
        let pattern = tag + src + #"['"]([^'"{>]*\{(?:[^{}]|\{[^}>]+\})+\})['"][^>]*>"#
            + "|" + tag + "(?:" + data + "[sS][rR][cC]|[sS][rR][cC])" + space + "*=" + space + #"*['"]([^'">]+)['"][^>]*>"#
            + "|" + tag + data + #"[^=>]*="# + space + #"*['"]([^'">]*)['"][^>]*>"#
        return try! NSRegularExpression(pattern: pattern)
    }()
    private static let parameters = try! NSRegularExpression(pattern: space + "*," + space + #"*(?=\{)"#)

    static func convert(_ input: String?, timeout: TimeInterval = 2.5) throws -> String {
        guard let input else { return "" }
        guard input.utf8.count <= maximumBytes else { throw ReaderError.unsupported("HTML 格式化文本超过 2 MiB") }
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        var matched = 0
        func ensureTime() throws {
            guard ProcessInfo.processInfo.systemUptime < deadline else { throw ReaderError.unsupported("HTML 格式化超过执行时间限制") }
        }
        func replace(_ text: String, _ regex: NSRegularExpression, _ value: (NSTextCheckingResult, NSString) throws -> String) throws -> String {
            try ensureTime()
            let ns = text as NSString
            var result = "", position = 0, bytes = 0, failure: Error?
            func append(_ part: String) throws {
                bytes += part.utf8.count
                guard bytes <= maximumOutput else { throw ReaderError.unsupported("HTML 格式化输出超过 8 MiB") }
                result.append(part)
            }
            regex.enumerateMatches(in: text, options: [.reportProgress, .reportCompletion], range: NSRange(location: 0, length: ns.length)) { match, _, stop in
                do {
                    try ensureTime()
                    guard let match else { return }
                    matched += 1
                    guard matched <= maximumMatches else { throw ReaderError.unsupported("HTML 格式化匹配超过 16384 次") }
                    try append(ns.substring(with: NSRange(location: position, length: match.range.location - position)))
                    try append(value(match, ns))
                    position = NSMaxRange(match.range)
                } catch { failure = error; stop.pointee = true }
            }
            if let failure { throw failure }
            try ensureTime()
            try append(ns.substring(from: position))
            return result
        }
        var text = input
        for (regex, replacement) in formatting { text = try replace(text, regex) { _, _ in replacement } }
        return try replace(text, image) { match, ns in
            var path = "", parameter = ""
            for group in 1...3 where match.range(at: group).location != NSNotFound {
                path = ns.substring(with: match.range(at: group))
                if group == 1 {
                    let value = path as NSString
                    var first: NSTextCheckingResult?, timedOut = false
                    parameters.enumerateMatches(in: path, options: [.reportProgress], range: NSRange(location: 0, length: value.length)) { part, _, stop in
                        if ProcessInfo.processInfo.systemUptime >= deadline { timedOut = true; stop.pointee = true }
                        if let part { first = part; stop.pointee = true }
                    }
                    if timedOut { throw ReaderError.unsupported("HTML 图片参数超过执行时间限制") }
                    if let first { parameter = "," + value.substring(from: NSMaxRange(first.range)); path = value.substring(to: first.range.location) }
                }
                break
            }
            return "<img src=\"" + trim(path) + parameter + "\">"
        }
    }
    // Kotlin Char.isWhitespace uses both JDK isWhitespace and isSpaceChar.
    private static func trim(_ input: String) -> String {
        func blank(_ char: UInt16) -> Bool {
            (9...13).contains(char) || (28...32).contains(char) || char == 160 || char == 5760
                || (8192...8202).contains(char) || [8232,8233,8239,8287,12288].contains(char)
        }
        let ns = input as NSString
        var first = 0, last = ns.length
        while first < last && blank(ns.character(at: first)) { first += 1 }
        while first < last && blank(ns.character(at: last - 1)) { last -= 1 }
        return ns.substring(with: NSRange(location: first, length: last - first))
    }
    static let javascript = #"""
    java.htmlFormat=function(value){
      if(arguments.length!==1||value===null)throw new Error('htmlFormat 需要一个非 null 参数');
      var text=String(value);
      for(var i=0;i<text.length;i++){
        var char=text.charCodeAt(i);
        if(char>=0xd800&&char<=0xdbff){var next=text.charCodeAt(++i);if(!(next>=0xdc00&&next<=0xdfff))__unsupported('HTML 格式化的未配对 UTF-16 代理尚未兼容');}
        else if(char>=0xdc00&&char<=0xdfff)__unsupported('HTML 格式化的未配对 UTF-16 代理尚未兼容');
      }
      return Packages.java.lang.String(JSON.parse(__htmlFormat(text)));
    };
    """#
}
