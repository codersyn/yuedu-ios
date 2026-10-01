import Foundation
import CoreFoundation

enum ScriptStateHost {
    static func call(_ owner: String, _ method: String, _ payload: String,
                     variables: RuleVariables, bindings: [String: Any]) throws -> String {
        guard payload.utf8.count <= 2 * 1024 * 1024,
              let args = try JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [Any] else {
            throw ReaderError.unsupported("变量／缓存参数超过限制或格式无效")
        }
        let store = variables.store
        func text(_ index: Int) throws -> String {
            guard args.indices.contains(index), let value = args[index] as? String else {
                throw ReaderError.unsupported(owner + "." + method + " 需要字符串参数")
            }
            return value
        }
        func seconds(_ index: Int) throws -> Int {
            guard args.indices.contains(index) else { return 0 }
            guard let value = args[index] as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID(),
                  value.doubleValue.isFinite, value.doubleValue.rounded() == value.doubleValue,
                  value.doubleValue >= 0, value.doubleValue <= Double(Int32.max) else {
                throw ReaderError.unsupported("缓存有效期需要非负整数秒")
            }
            return value.intValue
        }
        func scope() throws -> RuleVariables {
            if let scope = variables.scope(owner) { return scope }
            guard let source = bindings["source"] as? [String: Any], let sourceID = source["bookSourceUrl"] as? String else {
                throw ReaderError.unsupported(owner + "." + method + " 缺少对象上下文")
            }
            let namespace: String
            if owner == "source" { namespace = ScriptStateStore.namespace("source", sourceID) }
            else {
                guard let book = bindings["book"] as? [String: Any], let bookID = book["bookUrl"] as? String else {
                    throw ReaderError.unsupported("缺少书籍变量上下文")
                }
                if owner == "book" { namespace = ScriptStateStore.namespace("book", sourceID, bookID) }
                else {
                    guard let chapter = bindings["chapter"] as? [String: Any], let chapterID = chapter["url"] as? String else {
                        throw ReaderError.unsupported("缺少章节变量上下文")
                    }
                    namespace = ScriptStateStore.namespace("chapter", sourceID, bookID, chapterID)
                }
            }
            return RuleVariables(store: store, owner: owner, namespace: namespace)
        }
        var result: Any = NSNull()
        if owner == "source" {
            let source = bindings["source"] as? [String: Any] ?? [:]
            switch method {
            case "getKey": result = source["bookSourceUrl"] as? String ?? ""
            case "getTag": result = source["bookSourceName"] as? String ?? ""
            case "getSource": result = source
            case "get": result = try scope().own(text(0))
            case "put":
                let value = try text(1); try scope().put(text(0), value); result = value
            case "getVariable", "setVariable":
                let id = source["bookSourceUrl"] as? String ?? ""
                let namespace = ScriptStateStore.namespace("sourceCustom", id)
                if method == "getVariable" { result = try ScriptStateStore.object(store.read(namespace, "custom")) as? String ?? "" }
                else {
                    guard args.count == 1 else { throw ReaderError.unsupported("source.setVariable 需要字符串或 null") }
                    let value = args[0] is NSNull ? nil : try ScriptStateStore.value(text(0))
                    try store.write(namespace, "custom", value: value)
                }
            default: throw ReaderError.unsupported("尚未实现阅读宿主 API：source." + method)
            }
        } else if owner == "book" || owner == "chapter" {
            let scope = try scope()
            switch method {
            case "getVariable": result = try scope.own(owner == "book" && args.isEmpty ? "custom" : text(0))
            case "putVariable":
                let key = try text(0)
                guard args.count == 2 else { throw ReaderError.unsupported(owner + ".putVariable 需要键与字符串或 null") }
                if args[1] is NSNull { try scope.remove(key) } else { try scope.put(key, text(1)) }
                // Both Book and BookChapter overrides return true, including deletion of an absent key.
                result = true
            case "put" where owner == "book":
                guard args.count == 1 else { throw ReaderError.unsupported("book.put 需要字符串或 null") }
                if args[0] is NSNull { try scope.remove("custom") } else { try scope.put("custom", text(0)) }
            case "get" where owner == "book": result = try scope.own("custom")
            default: throw ReaderError.unsupported("尚未实现阅读宿主 API：" + owner + "." + method)
            }
        } else if owner == "cache" {
            let key = try text(0)
            switch method {
            case "put", "putMemory":
                guard args.count >= 3, args.count <= 5, let kind = args[1] as? String,
                      ["string", "bytes", "json"].contains(kind) else { throw ReaderError.unsupported("缓存值类型不受支持") }
                if kind == "bytes" {
                    guard let bytes = args[2] as? [Int], bytes.allSatisfy({ (-128...255).contains($0) }) else {
                        throw ReaderError.unsupported("缓存字节值超出范围")
                    }
                }
                let value = try ScriptStateStore.value(args[2], kind: kind)
                if method == "put" { try store.write(kind == "bytes" ? "cacheBytes" : "cache", key, value: value, seconds: seconds(3)) }
                let memoryValue = method == "put" && args.count == 5 ? try ScriptStateStore.value(args[4], kind: kind == "bytes" ? "bytes" : "json") : value
                try store.write("cacheMemory", key, value: memoryValue, seconds: method == "put" ? seconds(3) : 0, memoryOnly: true)
            case "putFile":
                try store.write("cacheFile", key, value: ScriptStateStore.value(text(1)), seconds: seconds(2))
            case "getFile": result = try ScriptStateStore.object(store.read("cacheFile", key))
            case "getByteArray": result = try ScriptStateStore.object(store.read("cacheBytes", key))
            case "getFromMemory", "getMemory": result = try ScriptStateStore.object(store.read("cacheMemory", key, memoryOnly: true))
            case "get", "getInt", "getLong", "getDouble", "getFloat":
                let value = try ScriptStateStore.object(store.read("cache", key))
                if method == "get" { result = value }
                else if let text = value as? String {
                    if method == "getInt", let number = Int32(text) { result = number }
                    if method == "getLong", let number = Int64(text) {
                        guard (-9007199254740991...9007199254740991).contains(number) else { throw ReaderError.unsupported("cache.getLong 超出 JS 精确整数范围") }
                        result = number
                    }
                    if method == "getDouble", let number = Double(text), number.isFinite { result = number }
                    if method == "getFloat", let number = Float(text), number.isFinite { result = number }
                }
            case "delete":
                for namespace in ["cache", "cacheBytes", "cacheFile"] { try store.write(namespace, key, value: nil) }
                try store.write("cacheMemory", key, value: nil, memoryOnly: true)
            case "deleteMemory": try store.write("cacheMemory", key, value: nil, memoryOnly: true)
            case "deleteFile": try store.write("cacheFile", key, value: nil)
            default: throw ReaderError.unsupported("尚未实现阅读宿主 API：cache." + method)
            }
        } else { throw ReaderError.unsupported("脚本状态对象不受支持") }
        return String(decoding: try JSONSerialization.data(withJSONObject: result, options: [.fragmentsAllowed]), as: UTF8.self)
    }
}
