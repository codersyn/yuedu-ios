import Foundation
import JavaScriptCore
import Darwin

/// Fresh VM per evaluation. No filesystem/process host; HTTP uses a bounded context.
/// The watchdog is WebKit SPI, resolved at runtime; absence fails closed.
enum ScriptRuntime {
    enum ScriptError: Error, LocalizedError {
        case unavailable, tooLarge, failed(String)
        var errorDescription: String? {
            switch self {
            case .unavailable: return "当前系统没有可用的脚本终止接口，无法安全执行此 JS 规则。"
            case .tooLarge: return "JS 规则或返回数据超过执行限制。"
            case .failed(let message): return "JS 执行失败：\(message)"
            }
        }
    }
    private typealias SetLimit = @convention(c) (JSContextGroupRef?, Double,
        (@convention(c) (JSContextRef?, UnsafeMutableRawPointer?) -> Bool)?, UnsafeMutableRawPointer?) -> Void

    static func evaluate(_ code: String, result: Any = "", baseURL: String = "",
                         bindings: [String: Any] = [:], library: String = "", variables: RuleVariables = RuleVariables(), network: ScriptNetwork? = nil, cookies: HTTPCookieStorage? = nil,
                         extract: ((String, String, Bool) throws -> String)? = nil,
                         elements: ((String, String, Bool) throws -> [String])? = nil) throws -> Any? {
        guard code.utf8.count + library.utf8.count <= 256 * 1024 else { throw ScriptError.tooLarge }
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "JSContextGroupSetExecutionTimeLimit"),
              let context = JSContext(virtualMachine: JSVirtualMachine()) else { throw ScriptError.unavailable }
        let setLimit = unsafeBitCast(symbol, to: SetLimit.self)
        setLimit(JSContextGetGroup(context.jsGlobalContextRef), 0.5, nil, nil)
        context.setObject(result, forKeyedSubscript: "result" as NSString)
        context.setObject(baseURL, forKeyedSubscript: "baseUrl" as NSString)
        for (name, value) in bindings { context.setObject(value, forKeyedSubscript: name as NSString) }
        let getVariable: @convention(block) (String) -> String = { variables.get($0) }
        let putVariable: @convention(block) (String, String) -> Void = { [weak context] key, value in
            do { try variables.put(key, value) }
            catch { context?.exception = JSValue(newErrorFromMessage: error.localizedDescription, in: context) }
        }
        context.setObject(getVariable, forKeyedSubscript: "__getVariable" as NSString)
        context.setObject(putVariable, forKeyedSubscript: "__putVariable" as NSString)
        let networkBlock: @convention(block) (String, String, String, String) -> String = { [weak context] url, method, body, headers in
            do {
                guard let network else { throw ReaderError.unsupported("当前执行阶段没有脚本网络上下文") }
                var requestContext = RuleContext()
                requestContext.bindings = bindings; requestContext.library = library
                requestContext.variables = variables; requestContext.network = network
                requestContext.cookies = cookies
                return try network.request(url, method: method, body: body, headersJSON: headers,
                    baseURL: baseURL.isEmpty ? nil : baseURL, context: requestContext)
            } catch {
                context?.exception = JSValue(newErrorFromMessage: error.localizedDescription, in: context)
                return ""
            }
        }
        context.setObject(networkBlock, forKeyedSubscript: "__network" as NSString)
        let utility: @convention(block) (String, String, String) -> String = { [weak context] method, input, option in
            do { return try ScriptUtilities.call(method, input: input, option: option) }
            catch { context?.exception = JSValue(newErrorFromMessage: error.localizedDescription, in: context); return "" }
        }
        context.setObject(utility, forKeyedSubscript: "__utility" as NSString)
        let cookieBlock: @convention(block) (String, String, String) -> String = { [weak context] method, url, value in
            do { return try ScriptCookies.call(method, url: url, value: value, storage: cookies) }
            catch { context?.exception = JSValue(newErrorFromMessage: error.localizedDescription, in: context); return "" }
        }
        context.setObject(cookieBlock, forKeyedSubscript: "__cookie" as NSString)
        let stringBlock: @convention(block) (String, String, Bool) -> String = { [weak context] rule, html, element in
            do {
                guard let extract else { throw ScriptError.failed("当前阶段没有 java.getString 解析上下文") }
                return try extract(rule, html, element)
            } catch {
                context?.exception = JSValue(newErrorFromMessage: error.localizedDescription, in: context)
                return ""
            }
        }
        let elementsBlock: @convention(block) (String, String, Bool) -> [String] = { [weak context] rule, html, element in
            do {
                guard let elements else { throw ScriptError.failed("当前阶段没有 java.getElements 解析上下文") }
                return try elements(rule, html, element)
            } catch {
                context?.exception = JSValue(newErrorFromMessage: error.localizedDescription, in: context)
                return []
            }
        }
        let decode: @convention(block) (String) -> String = { [weak context] text in
            guard let data = Data(base64Encoded: text.filter { !$0.isWhitespace }), let value = String(data: data, encoding: .utf8) else {
                context?.exception = JSValue(newErrorFromMessage: "Base64 内容不是有效的 UTF-8 文本", in: context)
                return ""
            }
            return value
        }
        let encode: @convention(block) (String) -> String = { Data($0.utf8).base64EncodedString() }
        let resolve: @convention(block) (String) -> String = { [weak context] value in
            guard let base = URL(string: baseURL), let url = URL(string: value, relativeTo: base)?.absoluteURL,
                  ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
                context?.exception = JSValue(newErrorFromMessage: "规则未返回有效 URL", in: context)
                return ""
            }
            return url.absoluteString
        }
        context.setObject(resolve, forKeyedSubscript: "__resolve" as NSString)
        context.setObject(stringBlock, forKeyedSubscript: "__extract" as NSString)
        context.setObject(elementsBlock, forKeyedSubscript: "__elements" as NSString)
        context.setObject(decode, forKeyedSubscript: "__decode" as NSString)
        context.setObject(encode, forKeyedSubscript: "__encode" as NSString)
        context.evaluateScript("""
        Object.defineProperty(Array.prototype, 'size', {value:function(){return this.length;}});
        Object.defineProperty(Array.prototype, 'get', {value:function(i){return this[i];}});
        Object.defineProperty(Array.prototype, 'isEmpty', {value:function(){return this.length===0;}});
        function __element(html) {
          return {__html:html, text:function(){return __extract('text',html,true);},
            html:function(){return __extract('html',html,true);},
            attr:function(name){return __extract('@'+name,html,true);},
            select:function(rule){return __elements(rule,html,true).map(__element);},
            toString:function(){return html;}};
        }
        function __response(url,method,body,headers) {
          var value=JSON.parse(__network(String(url),method,String(body),JSON.stringify(headers || {})));
          return {body:function(){return value.body;},code:function(){return value.code;},
            header:function(name){return value.headers[String(name).toLowerCase()] || '';},
            headers:function(){return value.headers;},url:function(){return value.url;}};
        }
        var java = {
          getCookie:function(url,key){return __cookie(arguments.length===2?'getKey':'get',String(url),key===undefined?'':String(key));},
          get:function(key,headers){if(arguments.length===2)return __response(key,'GET','',headers);if(arguments.length!==1)throw new Error('java.get 需要变量名或 URL 与请求头');return __getVariable(String(key));},
          put:function(key,value){if(arguments.length!==2)throw new Error('java.put 需要键和值');__putVariable(String(key),String(value));},
          ajax:function(url){if(arguments.length!==1)throw new Error('java.ajax 需要 URL');return __response(url,'AUTO','',{}).body();},
          ajaxAll:function(urls){if(!Array.isArray(urls))throw new Error('java.ajaxAll 需要 URL 数组');return urls.map(function(url){return java.ajax(url);});},
          post:function(url,body,headers){if(arguments.length<2 || arguments.length>3)throw new Error('java.post 需要 URL、正文及可选请求头');return __response(url,'POST',body,headers);},
          getString:function(rule,isUrl){var s=__extract(String(rule),String(result),false);return isUrl===true && s?__resolve(s):s;},
          getStringList:function(rule){var s=__extract(String(rule),String(result),false);return s?s.split('\\n'):[];},
          getElements:function(rule){return __elements(String(rule),String(result),false).map(__element);},
          getElement:function(rule){var elements=java.getElements(rule);return elements.length ? elements[0] : null;},
          encodeURI:function(text){return encodeURI(String(text));},
          encodeURIComponent:function(text){return encodeURIComponent(String(text));},
          timeFormatUTC:function(time,format,offset){return JSON.parse(__utility('timeFormatUTC',String(time),JSON.stringify([format,offset])));},
          base64Decode:function(text){return __decode(String(text));},
          base64Encode:function(text){return __encode(String(text));}
        };
        var cookie = {
          get:function(url){return __cookie('get',String(url),'');},
          getCookie:function(url){return this.get(url);},
          getKey:function(url,key){return __cookie('getKey',String(url),String(key));},
          set:function(url,value){__cookie('set',String(url),String(value));},
          setCookie:function(url,value){this.set(url,value);},
          replaceCookie:function(url,value){this.set(url,value);},
          remove:function(url){__cookie('remove',String(url),'');},
          removeCookie:function(url){this.remove(url);}
        };
        ['md5Encode','md5Encode16','hexEncodeToString','hexDecodeToString','hexDecodeToByteArray',
         'base64DecodeToByteArray','strToBytes','timeFormat','randomUUID'].forEach(function(method){
          java[method]=function(input,option){return JSON.parse(__utility(method,String(input===undefined?'':input),option===undefined?'':String(option)));};
        });
        ['aesBase64Decode','aesBase64DecodeToString'].forEach(function(method){
          java[method]=function(data,key,transformation,iv){return JSON.parse(__utility(method,String(data),JSON.stringify([String(key),String(transformation || 'AES'),String(iv || '')])));};
        });
        """)
        guard context.exception == nil else { throw ScriptError.failed(context.exception.toString() ?? "初始化失败") }
        if !library.isEmpty {
            guard !library.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("http") else {
                throw ScriptError.failed("远程 jsLib 尚未加载")
            }
            context.evaluateScript(library)
            if let exception = context.exception { throw ScriptError.failed(exception.toString() ?? "jsLib 执行失败") }
        }
        let value = context.evaluateScript(code)
        if let exception = context.exception { throw ScriptError.failed(String((exception.toString() ?? "未知错误").prefix(300))) }
        guard let value, !value.isUndefined, !value.isNull else { return nil }
        // Normalize JS element wrappers so list rules can feed the native pipeline.
        context.setObject(value, forKeyedSubscript: "__value" as NSString)
        let normalized = context.evaluateScript("Array.isArray(__value) ? __value.map(function(x){return x && x.__html !== undefined ? x.__html : x;}) : (__value && __value.__html !== undefined ? __value.__html : __value)")
        if let exception = context.exception { throw ScriptError.failed(exception.toString() ?? "结果转换失败") }
        context.setObject(normalized, forKeyedSubscript: "__normalized" as NSString)
        let encoded = context.evaluateScript("JSON.stringify(__normalized)")
        if let exception = context.exception { throw ScriptError.failed(exception.toString() ?? "JSON 转换失败") }
        guard let json = encoded?.toString(), json.utf8.count <= 8 * 1024 * 1024 else { throw ScriptError.tooLarge }
        return try JSONSerialization.jsonObject(with: Data(json.utf8), options: [.fragmentsAllowed])
    }
}
