import Foundation

/// Chapter naming from the pinned historical AppPattern/StringUtils, including Int overflow.
enum ReaderChapterNumber {
    static let maximumBytes = 2 * 1024 * 1024
    // Character.digit(char, 10) from the pinned JDK; do not substitute the OS Unicode database.
    private static let decimalStarts: [UInt16] = [48,1632,1776,1984,2406,2534,2662,2790,2918,3046,3174,3302,3430,3558,3664,3792,3872,4160,4240,6112,6160,6470,6608,6784,6800,6992,7088,7232,7248,42528,43216,43264,43472,43504,43600,44016,65296]
    private static let chinese: [UInt16: Int32] = {
        var values: [UInt16: Int32] = [:]
        for text in ["零一二三四五六七八九十", "〇壹贰叁肆伍陆柒捌玖拾"] {
            for (i, char) in text.utf16.enumerated() { values[char] = Int32(i) }
        }
        values[0x4e24] = 2
        for (text, number): (String, Int32) in [("百佰",100),("千仟",1000),("万",10000),("亿",100000000)] {
            for char in text.utf16 { values[char] = number }
        }
        return values
    }()
    static func decimalDigit(_ char: UInt16) -> Int {
        for start in decimalStarts where char >= start && char - start < 10 { return Int(char - start) }
        return -1
    }
    static func fullToHalf(_ input: String) -> String {
        let chars = input.utf16.map { char -> UInt16 in
            if char == 0x3000 { return 32 }
            return (65281...65374).contains(char) ? char - 65248 : char
        }
        return String(decoding: chars, as: UTF16.self)
    }
    static func number(_ input: String?) -> Int32 {
        guard let input else { return -1 }
        let chars = fullToHalf(input).utf16.filter { !((9...13).contains($0) || $0 == 32) }
        if !chars.isEmpty {
            let signed = chars[0] == 43 || chars[0] == 45, negative = chars[0] == 45
            let limit: Int64 = negative ? 2147483648 : 2147483647
            var result: Int64 = 0, valid = chars.count > (signed ? 1 : 0)
            for char in chars.dropFirst(signed ? 1 : 0) {
                let digit = decimalDigit(char)
                if digit < 0 || result > (limit - Int64(digit)) / 10 { valid = false; break }
                result = result * 10 + Int64(digit)
            }
            if valid { return Int32(negative ? -result : result) }
        }
        var result: Int32 = 0, temporary: Int32 = 0, billion: Int32 = 0
        for (i, char) in chars.enumerated() {
            guard let value = chinese[char] else { return -1 }
            if value == 100000000 {
                result = (result &+ temporary) &* value
                billion = (billion &* 100000000) &+ result; result = 0; temporary = 0
            } else if value == 10000 {
                result = (result &+ temporary) &* value; temporary = 0
            } else if value >= 10 {
                if temporary == 0 { temporary = 1 }
                result = result &+ (value &* temporary); temporary = 0
            } else if i >= 2 && i == chars.count - 1, let previous = chinese[chars[i - 1]], previous > 10 {
                temporary = (value &* previous) / 10
            } else { temporary = (temporary &* 10) &+ value }
        }
        return result &+ (temporary &+ billion)
    }
    static func convert(_ input: String?) throws -> String? {
        guard let input else { return nil }
        guard input.utf8.count <= maximumBytes else { throw ReaderError.unsupported("章节数字文本超过 2 MiB") }
        let chars = Array(input.utf16)
        var start: Int?
        for (i, char) in chars.enumerated() {
            // The original Java dot excludes these five line terminators, not all whitespace.
            if [10,13,0x85,0x2028,0x2029].contains(char) { start = nil; continue }
            if let first = start {
                if char == 0x7ae0 && i > first + 1 {
                    let numeric = String(decoding: chars[(first + 1)..<i], as: UTF16.self)
                    return "第" + String(number(numeric)) + "章"
                }
            } else if char == 0x7b2c { start = i }
        }
        return input
    }
    static let javascript = #"""
    java.toNumChapter=function(value){
      if(arguments.length!==1)throw new Error('toNumChapter 需要一个参数');
      if(value===null)return null;
      var text=String(value);
      for(var i=0;i<text.length;i++){
        var char=text.charCodeAt(i);
        if(char>=0xd800&&char<=0xdbff){var next=text.charCodeAt(++i);if(!(next>=0xdc00&&next<=0xdfff))__unsupported('章节数字的未配对 UTF-16 代理尚未兼容');}
        else if(char>=0xdc00&&char<=0xdfff)__unsupported('章节数字的未配对 UTF-16 代理尚未兼容');
      }
      return Packages.java.lang.String(JSON.parse(__chapterNumber(text)));
    };
    """#
}
