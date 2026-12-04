import Foundation
import CryptoKit

/// In-memory source-session cache; credentials and fonts are never written to disk.
final class ReaderFontCache {
    private let lock = NSLock()
    private var values: [String: ReaderFont] = [:]
    private var order: [String] = []
    func query(_ key: Data?, build: () throws -> ReaderFont?) throws -> ReaderFont? {
        let digest = key.map { SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined() }
        lock.lock()
        if let digest, let value = values[digest] {
            order.removeAll { $0 == digest }; order.append(digest); lock.unlock(); return value
        }
        lock.unlock()
        guard let font = try build() else { return nil }
        lock.lock(); defer { lock.unlock() }
        if let digest {
            if let previous = values[digest] { return previous }
            guard font.weight <= 32 * 1024 * 1024 else { throw ReaderError.unsupported("字体对象超过 32 MiB 缓存预算") }
            while values.count >= 4 || values.values.reduce(0, { $0 + $1.weight }) + font.weight > 32 * 1024 * 1024 {
                values.removeValue(forKey: order.removeFirst())
            }
            values[digest] = font; order.append(digest)
        }
        return font
    }
}

final class ScriptFontHost {
    private let cache: ReaderFontCache
    private var fonts: [String: ReaderFont] = [:]
    private var ids: [ObjectIdentifier: String] = [:]
    init(cache: ReaderFontCache) { self.cache = cache }
    func call(_ method: String, payload: String, text: String, download: (String) throws -> Data) throws -> String {
        guard payload.utf8.count <= 8 * 1024 * 1024, text.utf8.count <= 12 * 1024 * 1024,
              let args = try JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any] else { throw ReaderError.unsupported("字体宿主参数超过预算或格式无效") }
        func font(_ field: String = "id") throws -> ReaderFont {
            guard let id = args[field] as? String, let value = fonts[id] else { throw ReaderError.configuration("字体对象不属于当前脚本") }; return value
        }
        let value: Any
        switch method {
        case "query":
            let kind = args["kind"] as? String ?? "other", cached = args["cache"] as? Bool ?? true
            var bytes: Data?
            if kind == "bytes" { bytes = Data(try ScriptBytes.values(args["data"] ?? NSNull()).map { UInt8(truncatingIfNeeded: $0) }) }
            let key = cached ? (kind == "string" ? Data(text.utf8) : bytes) : nil
            let result = try cache.query(key) {
                let input: Data
                if let bytes { input = bytes }
                else if kind == "string" {
                    if text.lowercased().hasPrefix("http://") || text.lowercased().hasPrefix("https://") { input = try download(text) }
                    else {
                        let blank = text.unicodeScalars.allSatisfy { value in
                            let n = value.value
                            return (9...13).contains(n) || (28...32).contains(n) || [0xa0,0x1680,0x2028,0x2029,0x202f,0x205f,0x3000].contains(n) || (0x2000...0x200a).contains(n)
                        }
                        if blank { return nil }
                        input = try ScriptCodecs.decode(text)
                    }
                } else { return nil }
                return try ReaderFont(input)
            }
            if let result {
                let identity = ObjectIdentifier(result)
                if let id = ids[identity] { value = ["id": id] }
                else {
                    guard fonts.count < 64, fonts.values.reduce(0, { $0 + $1.weight }) + result.weight <= 64 * 1024 * 1024 else { throw ReaderError.unsupported("脚本字体对象超过 64 个或 64 MiB") }
                    let id = "font-" + String(fonts.count + 1); fonts[id] = result; ids[identity] = id; value = ["id": id]
                }
            } else { value = NSNull() }
        case "getGlyfById": value = try font().glyph(id: ScriptCodecs.integer(args["point"] ?? NSNull(), name: "字形索引")) ?? (NSNull() as Any)
        case "getGlyfIdByUnicode": value = try font().unicodeToGlyphId[ScriptCodecs.integer(args["point"] ?? NSNull(), name: "Unicode"), default: 0]
        case "getGlyfByUnicode": value = (try font().unicodeToGlyph[ScriptCodecs.integer(args["point"] ?? NSNull(), name: "Unicode")] ?? nil).map { $0 as Any } ?? NSNull()
        case "getUnicodeByGlyf": value = try font().reverse(args["glyphNull"] as? Bool == true ? nil : text)
        case "isBlankUnicode": value = try ReaderFont.blank(ScriptCodecs.integer(args["point"] ?? NSNull(), name: "Unicode"))
        case "replace":
            let error = args["error"] is NSNull ? nil : try font("error"), correct = args["correct"] is NSNull ? nil : try font("correct")
            value = try ReaderFont.replace(text, error: error, correct: correct, filter: args["filter"] as? Bool ?? false)
        case "map": value = try font().map(args["name"] as? String ?? "", method: args["method"] as? String ?? "", key: args["key"] ?? NSNull(), value: args["value"] ?? NSNull())
        default: throw ReaderError.unsupported("字体宿主方法 " + method)
        }
        let data = try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed])
        guard data.count <= 8 * 1024 * 1024 else { throw ReaderError.unsupported("字体宿主输出超过 8 MiB") }
        return String(decoding: data, as: UTF8.self)
    }
    static let javascript = #"""
    (function(){
      var objects=Object.create(null),fontIDs=new WeakMap();
      function call(method,args,text){return JSON.parse(__font(method,JSON.stringify(args),text===undefined?'':text));}
      function key(value){var integer=__javaIntegerValue(value);if(integer!==undefined)return {kind:'integer',value:integer};if(__javaIsString(value))return {kind:'string',value:String(value)};return {kind:value===null?'null':typeof value==='number'?'number':typeof value==='boolean'?'boolean':'other'};}
      function map(id,name,glyph){
        var boxes=Object.create(null);
        function invoke(method,value){return call('map',{id:id,name:name,method:method,key:key(value)});}
        var methods={get:function(k){if(arguments.length!==1)throw new Error('Map.get 需要一个键');var value=invoke('get',k);if(value===null)return null;
            var descriptor=key(k);if(name==='unicodeToGlyph')return glyph(descriptor.value,value);
            var lookup=descriptor.kind+':'+String(descriptor.value);if(!boxes[lookup])boxes[lookup]=__javaWrapInteger(value);return boxes[lookup];},
          containsKey:function(k){if(arguments.length!==1)throw new Error('Map.containsKey 需要一个键');return invoke('containsKey',k);},
          containsValue:function(v){if(arguments.length!==1)throw new Error('Map.containsValue 需要一个值');return invoke('containsValue',v);},
          size:function(){if(arguments.length)throw new Error('Map.size 无参数');return invoke('size',null);},isEmpty:function(){if(arguments.length)throw new Error('Map.isEmpty 无参数');return invoke('isEmpty',null);}};
        return new Proxy(Object.create(null),{get:function(_,key){if(Object.prototype.hasOwnProperty.call(methods,key))return methods[key];__unsupported('字体 Map 属性／方法 '+String(key));}});
      }
      function wrap(value){
        if(value===null)return null;if(objects[value.id])return objects[value.id];
        var id=value.id,font={},glyphs=Object.create(null);Object.defineProperty(font,'__fontId',{value:id});
        fontIDs.set(font,id);
        function glyph(point,value){if(value===null)return null;if(!glyphs[point])glyphs[point]=Packages.java.lang.String(value);return glyphs[point];}
        font.toJSON=function(){__unsupported('字体对象在通用缓存／JSON 中的传递尚未兼容');};
        ['getGlyfById','getGlyfIdByUnicode','getGlyfByUnicode','isBlankUnicode'].forEach(function(method){font[method]=function(point){if(arguments.length!==1)throw new Error(method+' 需要一个索引');point=__javaInt(point);var value=call(method,{id:id,point:point});return value===null?null:method==='getGlyfByUnicode'?glyph(point,value):method==='getGlyfById'?Packages.java.lang.String(value):value;};});
        font.getUnicodeByGlyf=function(glyph){if(arguments.length!==1)throw new Error('getUnicodeByGlyf 需要轮廓');return call('getUnicodeByGlyf',{id:id,glyphNull:glyph===null},glyph===null?'':String(glyph));};
        ['unicodeToGlyphId','unicodeToGlyph','glyphToUnicode'].forEach(function(name){Object.defineProperty(font,name,{value:map(id,name,glyph)});});
        objects[id]=font;return font;
      }
      java.queryTTF=function(data,useCache){
        if(arguments.length<1||arguments.length>2||(arguments.length===2&&typeof useCache!=='boolean'))throw new Error('queryTTF 需要字体及可选 Boolean 缓存开关');
        var kind=__javaIsString(data)?'string':Array.isArray(data)&&data.__byteArray?'bytes':'other';
        return wrap(call('query',{kind:kind,cache:useCache===undefined?true:useCache,data:kind==='bytes'?Array.from(data):null},kind==='string'?String(data):''));
      };
      java.queryBase64TTF=function(data){if(arguments.length!==1)throw new Error('queryBase64TTF 需要字符串或 null');return java.queryTTF(data===null?null:String(data));};
      java.replaceFont=function(text,error,correct,filter){
        if(arguments.length<3||arguments.length>4||text===null||(arguments.length===4&&typeof filter!=='boolean'))throw new Error('replaceFont 需要文本、两个字体及可选 Boolean filter');
        if(error!==null&&!fontIDs.has(error)||correct!==null&&!fontIDs.has(correct))throw new Error('replaceFont 需要 QueryTTF 或 null');
        return Packages.java.lang.String(call('replace',{error:error===null?null:fontIDs.get(error),correct:correct===null?null:fontIDs.get(correct),filter:filter===true},String(text)));
      };
    })();
    """#
}
