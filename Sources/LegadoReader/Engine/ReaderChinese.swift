import Foundation
import CryptoKit

/// Pinned quick-transfer-core UTF-16 longest matching, with Legado's t2s exclusions.
public enum ReaderChinese {
    static let maximumBytes = 2 * 1024 * 1024
    private struct Node {
        var next: [UInt16: Int] = [:]
        var value: [UInt16]?
    }
    private struct Dictionary {
        var characters: [UInt16: UInt16] = [:]
        var nodes = [Node()]
        var maximumLength = 2
        mutating func add(_ key: [UInt16], _ value: [UInt16]) {
            guard !key.isEmpty else { return }
            var node = 0
            for char in key {
                if let next = nodes[node].next[char] { node = next }
                else {
                    let next = nodes.count
                    nodes[node].next[char] = next
                    nodes.append(Node()); node = next
                }
            }
            nodes[node].value = value
        }
        init(_ text: String, exclusions: [String]) {
            for line in text.split(separator: "\n", omittingEmptySubsequences: false) where !line.isEmpty && !line.hasPrefix("#") {
                guard let divider = line.firstIndex(of: "=") else { continue }
                let key = Array(line[..<divider].utf16), value = Array(line[line.index(after: divider)...].utf16)
                if key.count == 1 && value.count == 1 { characters[key[0]] = value[0] }
                else { maximumLength = max(maximumLength, key.count); add(key, value) }
            }
            for word in exclusions {
                let chars = Array(word.utf16)
                if chars.count == 1 { characters.removeValue(forKey: chars[0]) }
                else { add(chars, chars) }
            }
        }
    }
    private static let exclusions: [String] = ["槃","划槳","列根","雪梨","雪糕","多士","起司","芝士","沙芬","母音","华乐","民乐","晶元","晶片","映像","明覆","明瞭","新力","新喻","零錢","零钱","離線","碟片","模組","桌球","案頭","機車","電漿","鳳梨","魔戒","載入","菲林","整合","變數","解碼","散钱","插水","房屋","房价","快取","德士","建立","常式","席丹","布殊","布希","巴哈","巨集","夜学","向量","半形","加彭","列印","函式","全形","光碟","介面","乳酪","沈船","永珍","演化","牛油","相容","磁碟","菲林","規則","酵素","雷根","饭盒","路易斯","非同步","出租车","周杰倫","马铃薯","馬鈴薯","機械人","電單車","電扶梯","音效卡","飆車族","點陣圖","個入球","顆進球","沃尓沃","晶片集","斯瓦巴","斜角巷","战列舰","快速面","希特拉","太空梭","吐瓦魯","吉布堤","吉布地","史太林","南冰洋","区域网","波札那","解析度","酷洛米","金夏沙","魔獸紀元","高空彈跳","铁达尼号","太空战士","埃及妖后","吉里巴斯","附加元件","魔鬼終結者","純文字檔案","奇幻魔法Melody","列支敦斯登"]
    private static let dictionaries: Result<[String: Dictionary], Error> = Result {
        var values: [String: Dictionary] = [:]
        for (method, expected) in [("s2t", "b43d95dfaa76e266aecbe392ee5f08023b1832474e597feaaf0945ca0eb13f8b"), ("t2s", "7c8ded21e47fdf392866957e17bf2bf1702307219e7ea8a342243e477e7da6fa")] {
            guard let url = Bundle.main.url(forResource: method, withExtension: "txt", subdirectory: "ChineseTransfer"),
                let data = try? Data(contentsOf: url), data.count <= maximumBytes,
                SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == expected,
                let text = String(data: data, encoding: .utf8) else {
                throw ReaderError.unsupported("原繁简词典资源缺失或校验失败：" + method)
            }
            values[method] = Dictionary(text, exclusions: method == "t2s" ? exclusions : [])
        }
        return values
    }
    public static func convert(_ method: String, _ input: String, timeout: TimeInterval = 2.5) throws -> String {
        guard input.utf8.count <= maximumBytes else { throw ReaderError.unsupported("繁简转换文本超过 2 MiB") }
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        guard let dictionary = try dictionaries.get()[method] else { throw ReaderError.unsupported("未知繁简转换：" + method) }
        let chars = Array(input.utf16)
        var output: [UInt16] = [], position = 0, iterations = 0
        output.reserveCapacity(chars.count)
        while position < chars.count {
            if iterations % 256 == 0 && ProcessInfo.processInfo.systemUptime >= deadline { throw ReaderError.unsupported("繁简转换超过执行时间限制") }
            iterations += 1
            var node = 0, found: [UInt16]?, end = position
            for offset in position..<min(chars.count, position + dictionary.maximumLength) {
                guard let next = dictionary.nodes[node].next[chars[offset]] else { break }
                node = next
                if let value = dictionary.nodes[node].value { found = value; end = offset + 1 }
            }
            if let found { output.append(contentsOf: found); position = end }
            else { output.append(dictionary.characters[chars[position]] ?? chars[position]); position += 1 }
            guard output.count <= 4 * 1024 * 1024 else { throw ReaderError.unsupported("繁简转换输出超过容量限制") }
        }
        guard ProcessInfo.processInfo.systemUptime < deadline else { throw ReaderError.unsupported("繁简转换超过执行时间限制") }
        let text = String(decoding: output, as: UTF16.self)
        guard text.utf8.count <= 8 * 1024 * 1024 else { throw ReaderError.unsupported("繁简转换输出超过 8 MiB") }
        return text
    }
    static let javascript = #"""
    ['s2t','t2s'].forEach(function(method){java[method]=function(value){
      if(arguments.length!==1||value===null)throw new Error(method+' 需要一个非 null 参数');
      var text=String(value);
      for(var i=0;i<text.length;i++){
        var char=text.charCodeAt(i);
        if(char>=0xd800&&char<=0xdbff){var next=text.charCodeAt(++i);if(!(next>=0xdc00&&next<=0xdfff))__unsupported('繁简转换的未配对 UTF-16 代理尚未兼容');}
        else if(char>=0xdc00&&char<=0xdfff)__unsupported('繁简转换的未配对 UTF-16 代理尚未兼容');
      }
      return Packages.java.lang.String(JSON.parse(__chinese(method,text)));
    };});
    """#
}
