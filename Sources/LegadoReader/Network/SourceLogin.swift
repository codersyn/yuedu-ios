import Foundation
import LegadoImport

public struct SourceLoginRow: Identifiable {
    public let id: Int
    public let name: String
    public let type: String
    public let action: String?
    public static func decode(_ value: Any?) throws -> [SourceLoginRow] {
        guard let value, !(value is NSNull) else { return [] }
        guard let text = value as? String else { throw ReaderError.configuration("loginUi 需要 JSON 字符串") }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return [] }
        guard text.utf8.count <= 65536, let rows = try SourceRuleJSON.decode(text) as? [[String: Any]], rows.count <= 64 else {
            throw ReaderError.configuration("loginUi 需要最多 64 行的 JSON 数组")
        }
        let decoded = try rows.enumerated().map { index, row in
            guard let name = row["name"] as? String ?? (row["name"] == nil ? "" : nil), name.utf8.count <= 4096,
                  let type = row["type"] as? String ?? (row["type"] == nil ? "text" : nil),
                  row["action"] == nil || row["action"] is NSNull || row["action"] is String,
                  (row["action"] as? String)?.utf8.count ?? 0 <= 65536 else { throw ReaderError.configuration("loginUi 第 \(index + 1) 行格式无效") }
            return SourceLoginRow(id: index, name: name, type: type, action: row["action"] as? String)
        }
        _ = try inputNames(decoded)
        return decoded
    }
    static func inputNames(_ rows: [SourceLoginRow]) throws -> [String] {
        var seen: [String: String] = [:]
        var names: [String] = []
        for row in rows where row.type == "text" || row.type == "password" {
            if let previous = seen[row.name], !previous.utf16.elementsEqual(row.name.utf16) {
                throw ReaderError.unsupported("登录输入名称在 Swift 中等价但原 UTF-16 不同，尚未兼容独立表单值")
            }
            seen[row.name] = row.name
            names.append(row.name)
        }
        return names
    }
    static func values(_ input: [String: String], rows: [SourceLoginRow]) throws -> [String: String] {
        var data: [String: String] = [:]
        for name in try inputNames(rows) { data[name] = input[name] ?? "" }
        guard try JSONSerialization.data(withJSONObject: data).count <= 65536 else { throw ReaderError.configuration("登录表单超过 64 KiB") }
        return data
    }
}

enum ScriptResponse {
    static func value(_ page: ReaderPage) -> [String: Any] {
        ["body": page.html, "url": page.url.absoluteString, "code": page.status, "headers": page.headers]
    }
    static func page(_ value: Any?) throws -> ReaderPage {
        guard let map = value as? [String: Any], let body = map["body"] as? String, body.utf8.count <= 8 * 1024 * 1024,
              let url = map["url"] as? String, url.utf8.count <= 65536, let code = map["code"] as? Int,
              (100...599).contains(code), let headers = map["headers"] as? [String: String] else {
            throw ScriptRuntime.ScriptError.failed("loginCheckJs 必须返回 StrResponse 响应对象")
        }
        guard headers.reduce(0, { $0 + $1.key.utf8.count + $1.value.utf8.count }) <= 65536 else {
            throw ReaderError.unsupported("登录检查返回的响应头超过 64 KiB")
        }
        // Response metadata is not an outgoing request: framing and server
        // authentication fields must survive an unchanged StrResponse return.
        return ReaderPage(html: body, url: try SourceLink.resolve(url), status: code, headers: headers)
    }
    static let javascript = #"""
    function __wrapResponse(value){
      var headers={};Object.keys(value.headers).forEach(function(k){headers[k.toLowerCase()]=value.headers[k];});
      var rawResponse={request:function(){return {url:function(){return value.url;}};},
        code:function(){return value.code;},isSuccessful:function(){return value.code>=200&&value.code<300;},
        header:function(name){return headers[String(name).toLowerCase()]||'';},headers:function(){return headers;}};
      var response={body:function(){return value.body;},getBody:function(){return value.body;},
        code:function(){return value.code;},statusCode:function(){return value.code;},
        isSuccessful:function(){return value.code>=200&&value.code<300;},
        getUrl:function(){return value.url;},url:function(){return value.url;},
        header:function(name){return headers[String(name).toLowerCase()]||'';},
        headers:function(name){if(arguments.length>0){var found=headers[String(name).toLowerCase()];return found!==undefined?[found]:[];}return headers;},
        cookies:function(){var out={},raw=headers['set-cookie'];if(!raw)return out;
          String(raw).split(/,\s*(?=[^;,=\s]+=[^;,]*)/).forEach(function(part){
            var first=part.split(';')[0].trim(),eq=first.indexOf('=');
            if(eq>0)out[first.slice(0,eq).trim()]=first.slice(eq+1).trim();
          });return out;},
        raw:function(){return rawResponse;},
        toJSON:function(){return value;}};
      return response;
    }
    """#
}
