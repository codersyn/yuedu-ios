import Foundation
import JavaScriptCore
import Darwin
#if canImport(LegadoImport)
import LegadoImport
#endif

/// Fresh VM per evaluation. No filesystem/process host; HTTP uses a bounded context.
/// The watchdog is WebKit SPI, resolved at runtime; absence fails closed.
enum ScriptRuntime {
    enum ScriptError: Error, LocalizedError {
        case unavailable, tooLarge, failed(String), unsupported(String)
        var errorDescription: String? {
            switch self {
            case .unavailable: return "当前系统没有可用的脚本终止接口，无法安全执行此 JS 规则。"
            case .tooLarge: return "JS 规则或返回数据超过执行限制。"
            case .failed(let message): return "JS 执行失败：\(message)"
            case .unsupported(let message): return message
            }
        }
    }
    private typealias SetLimit = @convention(c) (JSContextGroupRef?, Double,
        (@convention(c) (JSContextRef?, UnsafeMutableRawPointer?) -> Bool)?, UnsafeMutableRawPointer?) -> Void

    static func evaluate(_ code: String, result: Any = "", baseURL: String = "",
                         bindings: [String: Any] = [:], library: String = "", variables: RuleVariables = RuleVariables(), network: ScriptNetwork? = nil, cookies: HTTPCookieStorage? = nil, interaction: ScriptInteraction? = nil,
                         extract: ((String, String, Bool, String) throws -> String)? = nil,
                         elements: ((String, String, Bool, String) throws -> [String])? = nil) throws -> Any? {
        guard code.utf8.count + library.utf8.count <= 256 * 1024 else { throw ScriptError.tooLarge }
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "JSContextGroupSetExecutionTimeLimit"),
              let context = JSContext(virtualMachine: JSVirtualMachine()) else { throw ScriptError.unavailable }
        let setLimit = unsafeBitCast(symbol, to: SetLimit.self)
        setLimit(JSContextGetGroup(context.jsGlobalContextRef), 0.5, nil, nil)
        context.setObject(result, forKeyedSubscript: "result" as NSString)
        context.setObject(baseURL, forKeyedSubscript: "baseUrl" as NSString)
        for (name, value) in bindings { context.setObject(value, forKeyedSubscript: name as NSString) }
        var nativeError: Error?
        weak var errorContext = context
        func fail(_ error: Error) {
            nativeError = error
            if let context = errorContext { context.exception = JSValue(newErrorFromMessage: error.localizedDescription, in: context) }
        }
        let unsupported: @convention(block) (String) -> Void = { name in
            fail(ScriptError.unsupported("尚未实现阅读宿主 API：" + name))
        }
        context.setObject(unsupported, forKeyedSubscript: "__unsupported" as NSString)
        if bindings["src"] == nil { context.setObject(result, forKeyedSubscript: "src" as NSString) }
        let setContent: @convention(block) (String, String) -> String = { [weak context] content, base in
            do {
                guard content.utf8.count <= 8 * 1024 * 1024, base.utf8.count <= 65536 else { throw ScriptError.tooLarge }
                return base.isEmpty ? "" : try SourceLink.resolve(base).absoluteString
            } catch { context?.exception = JSValue(newErrorFromMessage: error.localizedDescription, in: context); return "" }
        }
        context.setObject(setContent, forKeyedSubscript: "__setContent" as NSString)
        let browserBlock: @convention(block) (String, String, String) -> String = { [weak context] url, title, base in
            let start = ProcessInfo.processInfo.systemUptime
            defer { network?.excludeBrowserWait(ProcessInfo.processInfo.systemUptime - start) }
            do {
                guard let interaction else { throw ReaderInteractionError.unavailable }
                let page = try interaction.browse(url, title: title, base: base, storage: cookies)
                return String(decoding: try JSONSerialization.data(withJSONObject: ["body": page.html, "url": page.url.absoluteString,
                    "code": page.status, "headers": page.headers]), as: UTF8.self)
            } catch {
                nativeError = error
                context?.exception = JSValue(newErrorFromMessage: error.localizedDescription, in: context)
                return ""
            }
        }
        let toastBlock: @convention(block) (String) -> Void = { [weak context] text in
            do {
                guard let interaction else { throw ReaderInteractionError.unavailable }
                try interaction.toast(text)
            } catch {
                nativeError = error
                context?.exception = JSValue(newErrorFromMessage: error.localizedDescription, in: context)
            }
        }
        context.setObject(browserBlock, forKeyedSubscript: "__browser" as NSString)
        context.setObject(toastBlock, forKeyedSubscript: "__toast" as NSString)
        let getVariable: @convention(block) (String) -> String = { variables.get($0) }
        let putVariable: @convention(block) (String, String) -> Void = { key, value in
            do { try variables.put(key, value) }
            catch { fail(error) }
        }
        context.setObject(getVariable, forKeyedSubscript: "__getVariable" as NSString)
        context.setObject(putVariable, forKeyedSubscript: "__putVariable" as NSString)
        let networkBlock: @convention(block) (String, String, String, String, String) -> String = { url, method, body, headers, currentBase in
            do {
                guard let network else { throw ReaderError.unsupported("当前执行阶段没有脚本网络上下文") }
                var requestContext = RuleContext()
                requestContext.bindings = bindings; requestContext.library = library
                requestContext.variables = variables; requestContext.network = network
                requestContext.cookies = cookies
                requestContext.interaction = interaction
                return try network.request(url, method: method, body: body, headersJSON: headers,
                    baseURL: currentBase.isEmpty ? nil : currentBase, context: requestContext)
            } catch {
                fail(error)
                return ""
            }
        }
        context.setObject(networkBlock, forKeyedSubscript: "__network" as NSString)
        let utility: @convention(block) (String, String, String) -> String = { method, input, option in
            do { return try ScriptUtilities.call(method, input: input, option: option) }
            catch { fail(error); return "" }
        }
        context.setObject(utility, forKeyedSubscript: "__utility" as NSString)
        let cookieBlock: @convention(block) (String, String, String) -> String = { method, url, value in
            do { return try ScriptCookies.call(method, url: url, value: value, storage: cookies) }
            catch { fail(error); return "" }
        }
        context.setObject(cookieBlock, forKeyedSubscript: "__cookie" as NSString)
        let stringBlock: @convention(block) (String, String, Bool, String) -> String = { rule, html, element, base in
            do {
                guard let extract else { throw ScriptError.failed("当前阶段没有 java.getString 解析上下文") }
                return try extract(rule, html, element, base)
            } catch {
                fail(error)
                return ""
            }
        }
        let elementsBlock: @convention(block) (String, String, Bool, String) -> [String] = { rule, html, element, base in
            do {
                guard let elements else { throw ScriptError.failed("当前阶段没有 java.getElements 解析上下文") }
                return try elements(rule, html, element, base)
            } catch {
                fail(error)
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
        let resolve: @convention(block) (String, String) -> String = { [weak context] value, baseText in
            guard let base = URL(string: baseText), let url = URL(string: value, relativeTo: base)?.absoluteURL,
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
        var __parseContent=result, __parseBase=baseUrl;
        Object.defineProperty(Array.prototype, 'size', {value:function(){return this.length;}});
        Object.defineProperty(Array.prototype, 'get', {value:function(i){return this[i];}});
        Object.defineProperty(Array.prototype, 'isEmpty', {value:function(){return this.length===0;}});
        function __element(html) {
          var base=__parseBase;
          return {__html:html, text:function(){return __extract('text',html,true,base);},
            html:function(){return __extract('html',html,true,base);},
            attr:function(name){return __extract('@'+name,html,true,base);},
            select:function(rule){return __collection(__elements(rule,html,true,base).map(__element));},
            toString:function(){return html;}};
        }
        function __collection(elements) {
          Object.defineProperties(elements, {
            text:{value:function(){return this.map(function(e){return e.text();}).join(' ');}},
            html:{value:function(){return this.map(function(e){return e.html();}).join('\\n');}},
            attr:{value:function(name){return this.length ? this[0].attr(name) : '';}},
            toString:{value:function(){return this.map(String).join('\\n');}}
          });
          return elements;
        }
        function __response(url,method,body,headers) {
          var value=JSON.parse(__network(String(url),method,String(body),JSON.stringify(headers || {}),__parseBase));
          return {body:function(){return value.body;},code:function(){return value.code;},
            header:function(name){return value.headers[String(name).toLowerCase()] || '';},
            headers:function(){return value.headers;},url:function(){return value.url;}};
        }
        var java = {
          getCookie:function(url,key){return __cookie(arguments.length===2?'getKey':'get',String(url),key===undefined?'':String(key));},
          get:function(key,headers){if(arguments.length===2)return __response(key,'GET','',headers);if(arguments.length!==1)throw new Error('java.get 需要变量名或 URL 与请求头');return __getVariable(String(key));},
          put:function(key,value){if(arguments.length!==2)throw new Error('java.put 需要键和值');__putVariable(String(key),String(value));return String(value);},
          ajax:function(url){if(arguments.length!==1)throw new Error('java.ajax 需要 URL');return __response(url,'AUTO','',{}).body();},
          ajaxAll:function(urls){if(!Array.isArray(urls))throw new Error('java.ajaxAll 需要 URL 数组');return urls.map(function(url){return __response(url,'AUTO','',{});});},
          post:function(url,body,headers){if(arguments.length<2 || arguments.length>3)throw new Error('java.post 需要 URL、正文及可选请求头');return __response(url,'POST',body,headers);},
          setContent:function(content,base){
            var text=content && content.__html!==undefined ? content.__html : (typeof content==='string' ? content : JSON.stringify(content));
            if(text===undefined)throw new Error('java.setContent 需要可解析内容');
            var current=base===undefined || base===null ? __parseBase : String(base);
            __parseBase=__setContent(text,current);__parseContent=text;result=text;return '';
          },
          getString:function(rule,isUrl){if(arguments.length>2 || (arguments.length===2 && typeof isUrl!=='boolean')){__unsupported('java.getString 内容重载');return '';}var s=__extract(String(rule),String(__parseContent),false,__parseBase);return isUrl===true && s?__resolve(s,__parseBase):s;},
          getStringList:function(rule){if(arguments.length!==1){__unsupported('java.getStringList 内容／URL 重载');return [];}var s=__extract(String(rule),String(__parseContent),false,__parseBase);return s?s.split('\\n'):[];},
          getElements:function(rule){return __collection(__elements(String(rule),String(__parseContent),false,__parseBase).map(__element));},
          getElement:function(rule){return java.getElements(rule);},
          startBrowserAwait:function(url,title){
            if(arguments.length<1 || arguments.length>2)throw new Error('startBrowserAwait 仅支持 URL 与可选标题');
            var value=JSON.parse(__browser(String(url),title===undefined?'网页验证':String(title),__parseBase));
            return {url:value.url,body:function(){return value.body;},urlString:function(){return value.url;},
              code:function(){return value.code;},statusCode:function(){return value.code;},
              isSuccessful:function(){return value.code>=200 && value.code<300;},headers:function(){return value.headers;}};
          },
          toast:function(text){if(arguments.length!==1)throw new Error('java.toast 需要提示文本');__toast(String(text));},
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
        if(typeof source==='object' && source!==null)source.getKey=function(){return String(this.bookSourceUrl || '');};
        ['md5Encode','md5Encode16','hexEncodeToString','hexDecodeToString','hexDecodeToByteArray',
         'base64DecodeToByteArray','strToBytes','timeFormat','randomUUID'].forEach(function(method){
          java[method]=function(input,option){return JSON.parse(__utility(method,String(input===undefined?'':input),option===undefined?'':String(option)));};
        });
        ['aesBase64Decode','aesBase64DecodeToString'].forEach(function(method){
          java[method]=function(data,key,transformation,iv){return JSON.parse(__utility(method,String(data),JSON.stringify([String(key),String(transformation || 'AES'),String(iv || '')])));};
        });
        """)
        guard context.exception == nil else { throw ScriptError.failed(context.exception.toString() ?? "初始化失败") }
        let missing = ScriptCapabilities.unavailable.mapValues { Array($0).sorted() }
        let inventory = String(decoding: try JSONSerialization.data(withJSONObject: missing, options: [.sortedKeys]), as: UTF8.self)
        context.evaluateScript("""
        Object.entries(\(inventory)).forEach(function(entry){
          var owner=entry[0], target=globalThis[owner];
          if(target===undefined && owner==='cache') target=globalThis.cache={};
          if(!target) return;
          entry[1].forEach(function(name){if(target[name]===undefined)target[name]=function(){__unsupported(owner+'.'+name);};});
        });
        """)
        if !library.isEmpty {
            guard !ScriptCapabilities.remoteLibrary(library) else {
                throw ScriptError.unsupported("远程 jsLib 映射／URL 尚未加载")
            }
            context.evaluateScript(library)
            if let exception = context.exception {
                if let nativeError, exception.toString() == "Error: " + nativeError.localizedDescription { throw nativeError }
                throw ScriptError.failed(exception.toString() ?? "jsLib 执行失败")
            }
        }
        let value = context.evaluateScript(code)
        if let exception = context.exception {
            if let nativeError, exception.toString() == "Error: " + nativeError.localizedDescription { throw nativeError }
            throw ScriptError.failed(String((exception.toString() ?? "未知错误").prefix(300)))
        }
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
