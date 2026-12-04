import Foundation

/// Java replacement templates, with conservative structural evidence for literal fallback.
enum JavaRegexReplacement {
    enum Invalid: Error { case template }
    struct PatternInfo {
        var invalid = false
        var names: [String: Int] = [:]
        var extended = false
    }
    static func pattern(_ value: String) -> PatternInfo {
        let text = Array(value.utf16)
        var info = PatternInfo(), index = 0, groups = 0, captures = 0
        var classes: [Bool] = [], quoted = false
        // Extended-mode comments need a separate Java parser; do not infer invalid syntax.
        info.extended = value.range(of: #"\(\?[idmsuUx-]*x[idmsuUx-]*(?:\)|:)"#, options: .regularExpression) != nil
        while index < text.count {
            let c = text[index]
            if quoted {
                if c == 92, index + 1 < text.count, text[index + 1] == 69 { quoted = false; index += 2 }
                else { index += 1 }
                continue
            }
            if c == 92 {
                if index + 1 == text.count { info.invalid = true; break }
                if text[index + 1] == 81 { quoted = true }
                if !classes.isEmpty { classes[classes.count - 1] = false }
                index += 2; continue
            }
            if !classes.isEmpty {
                if c == 91 { classes[classes.count - 1] = false; classes.append(true) }
                else if c == 93 {
                    if classes.last == true { classes[classes.count - 1] = false }
                    else { classes.removeLast() }
                } else if c != 94 || classes.last != true { classes[classes.count - 1] = false }
                index += 1; continue
            }
            if c == 91 { classes.append(true) }
            else if c == 40 {
                groups += 1
                if index + 1 >= text.count || text[index + 1] != 63 { captures += 1 }
                else if index + 3 < text.count, text[index + 2] == 60, text[index + 3] != 61, text[index + 3] != 33 {
                    captures += 1
                    if let end = text[(index + 3)...].firstIndex(of: 62) {
                        let name = String(decoding: text[(index + 3)..<end], as: UTF16.self)
                        if name.range(of: #"^[A-Za-z][A-Za-z0-9]*$"#, options: .regularExpression) == nil { info.invalid = true }
                        else { if info.names[name] != nil { info.invalid = true }; info.names[name] = captures }
                    } else { info.invalid = true }
                }
            } else if c == 41 {
                if groups == 0 { info.invalid = true } else { groups -= 1 }
            }
            index += 1
        }
        info.invalid = !info.extended && (info.invalid || groups != 0 || !classes.isEmpty)
        return info
    }
    static func expand(_ template: String, match: NSTextCheckingResult, source: NSString,
                       info: PatternInfo, deadline: Date) throws -> String {
        let units = Array(template.utf16)
        var output: [UInt16] = []
        var index = 0
        func append(_ text: String) throws {
            guard output.count + text.utf16.count <= 16 * 1024 * 1024 else { throw ReaderError.unsupported("正则替换结果超过限制") }
            output.append(contentsOf: text.utf16)
        }
        while index < units.count {
            if Date() > deadline { throw ReaderError.unsupported("正则替换执行超时") }
            let c = units[index]
            if c == 92 {
                guard index + 1 < units.count else { throw Invalid.template }
                guard output.count < 16 * 1024 * 1024 else { throw ReaderError.unsupported("正则替换结果超过限制") }
                output.append(units[index + 1]); index += 2
            } else if c == 36 {
                index += 1
                guard index < units.count else { throw Invalid.template }
                let group: Int
                if units[index] == 123 {
                    guard let end = units[(index + 1)...].firstIndex(of: 125) else { throw Invalid.template }
                    let name = String(decoding: units[(index + 1)..<end], as: UTF16.self)
                    if info.extended { throw ReaderError.unsupported("Java 扩展模式的命名捕获结构尚待对照") }
                    guard let named = info.names[name], named < match.numberOfRanges else { throw Invalid.template }
                    group = named; index = end + 1
                } else {
                    guard (48...57).contains(units[index]) else { throw Invalid.template }
                    var number = Int(units[index] - 48); index += 1
                    guard number < match.numberOfRanges else { throw Invalid.template }
                    while index < units.count, (48...57).contains(units[index]) {
                        let next = number * 10 + Int(units[index] - 48)
                        if next >= match.numberOfRanges { break }
                        number = next; index += 1
                    }
                    group = number
                }
                let range = match.range(at: group)
                if range.location != NSNotFound { try append(source.substring(with: range)) }
            } else {
                let start = index
                while index < units.count, units[index] != 92, units[index] != 36 { index += 1 }
                guard output.count + index - start <= 16 * 1024 * 1024 else { throw ReaderError.unsupported("正则替换结果超过限制") }
                output.append(contentsOf: units[start..<index])
            }
        }
        return String(decoding: output, as: UTF16.self)
    }
    static func literal(_ text: String, pattern: String, replacement: String, deadline: Date) throws -> String {
        if pattern.isEmpty { return text }
        let source = text as NSString, token = pattern as NSString, insert = replacement as NSString
        var ranges: [NSRange] = [], cursor = 0, length = source.length
        while cursor <= source.length {
            let range = source.range(of: pattern, options: [.literal], range: NSRange(location: cursor, length: source.length - cursor))
            guard Date() <= deadline else { throw ReaderError.unsupported("字面替换执行超时") }
            if range.location == NSNotFound { break }
            guard Date() <= deadline, ranges.count < 100000 else { throw ReaderError.unsupported("字面替换执行时间或匹配数量超限") }
            length += insert.length - token.length
            guard length <= 16 * 1024 * 1024 else { throw ReaderError.unsupported("字面替换结果超过限制") }
            ranges.append(range); cursor = range.location + range.length
        }
        let output = NSMutableString(string: text)
        for range in ranges.reversed() {
            guard Date() <= deadline else { throw ReaderError.unsupported("字面替换执行超时") }
            output.replaceCharacters(in: range, with: replacement)
        }
        return output as String
    }
}
