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
                         bindings: [String: Any] = [:], library: String = "", libraryLoader: ScriptLibraryLoader? = nil, variables: RuleVariables = RuleVariables(), network: ScriptNetwork? = nil, cookies: HTTPCookieStorage? = nil, interaction: ScriptInteraction? = nil,
                         extract: ((String, String, Bool, String) throws -> String)? = nil,
                         strings: ((String, String, Bool, String) throws -> [String])? = nil,
                         elements: ((String, String, Bool, String) throws -> [String])? = nil) throws -> Any? {
        let libraries: [String]
        if let libraryLoader { libraries = try libraryLoader.resolve(library) }
        else {
            switch try ScriptLibrary.plan(library) {
            case .inline(let code): libraries = code.isEmpty ? [] : [code]
            case .resources(let resources):
                guard resources.isEmpty else { throw ScriptError.unsupported("当前阶段没有 jsLib 加载上下文") }
                libraries = []
            }
        }
        guard code.utf8.count + libraries.reduce(0, { $0 + $1.utf8.count }) <= 256 * 1024 else { throw ScriptError.tooLarge }
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "JSContextGroupSetExecutionTimeLimit"),
              let context = JSContext(virtualMachine: JSVirtualMachine()) else { throw ScriptError.unavailable }
        let setLimit = unsafeBitCast(symbol, to: SetLimit.self)
        setLimit(JSContextGetGroup(context.jsGlobalContextRef), 0.5, nil, nil)
        context.setObject(result, forKeyedSubscript: "result" as NSString)
        context.setObject(baseURL, forKeyedSubscript: "baseUrl" as NSString)
        for (name, value) in bindings { context.setObject(value, forKeyedSubscript: name as NSString) }
        var nativeError: Error?
        let fail: (Error) -> Void = { [weak context] error in
            nativeError = error
            if let context { context.exception = JSValue(newErrorFromMessage: error.localizedDescription, in: context) }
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
        let browserBlock: @convention(block) (String, String, String, Bool) -> String = { [weak context] url, title, base, refetch in
            do {
                guard let interaction else { throw ReaderInteractionError.unavailable }
                func browse() throws -> ReaderPage {
                    let start = ProcessInfo.processInfo.systemUptime
                    defer { network?.excludeBrowserWait(ProcessInfo.processInfo.systemUptime - start) }
                    return try interaction.browse(url, title: title, base: base, storage: cookies)
                }
                let page = try browse()
                if refetch {
                    guard let network else { throw ReaderError.unsupported("验证后重取需要脚本网络上下文") }
                    var requestContext = RuleContext()
                    requestContext.bindings = bindings; requestContext.library = library
                    requestContext.libraryLoader = libraryLoader; requestContext.variables = variables
                    requestContext.network = network; requestContext.cookies = cookies; requestContext.interaction = interaction
                    let value = try network.request(url, method: "AUTO", body: "", headersJSON: "{}",
                        baseURL: base.isEmpty ? nil : base, context: requestContext)
                    guard let response = try JSONSerialization.jsonObject(with: Data(value.utf8)) as? [String: Any],
                          let body = response["body"] as? String, !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        throw ReaderInteractionError.invalid
                    }
                    return value
                }
                guard !page.html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw ReaderInteractionError.invalid }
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
                requestContext.libraryLoader = libraryLoader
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
                guard html.utf8.count <= 8 * 1024 * 1024, rule.utf8.count <= 32 * 1024 else { throw ScriptError.tooLarge }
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
        let stringsBlock: @convention(block) (String, String, Bool, String) -> [String] = { rule, text, element, base in
            do {
                guard text.utf8.count <= 8 * 1024 * 1024, rule.utf8.count <= 32 * 1024 else { throw ScriptError.tooLarge }
                if let strings { return try strings(rule, text, element, base) }
                guard let extract else { throw ScriptError.unsupported("当前阶段没有字符串列表解析上下文") }
                let value = try extract(rule, text, element, base)
                return value.isEmpty ? [] : value.components(separatedBy: "\n")
            } catch { fail(error); return [] }
        }
        let unescape: @convention(block) (String) -> String = { text in
            do { return try HTML4Entities.unescape(text) }
            catch { fail(error); return "" }
        }
        let decode: @convention(block) (String) -> String = { [weak context] text in
            guard let data = Data(base64Encoded: text.filter { !$0.isWhitespace }), let value = String(data: data, encoding: .utf8) else {
                context?.exception = JSValue(newErrorFromMessage: "Base64 内容不是有效的 UTF-8 文本", in: context)
                return ""
            }
            return value
        }
        let encode: @convention(block) (String) -> String = { Data($0.utf8).base64EncodedString() }
        let resolve: @convention(block) (String, String) -> String = { value, baseText in
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("javascript") { return "" }
            guard let base = URL(string: baseText), let url = URL(string: trimmed, relativeTo: base)?.absoluteURL else {
                fail(ReaderError.invalidURL); return ""
            }
            guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
                fail(ReaderError.unsupported("URL 宿主仅支持 HTTP／HTTPS，其他协议尚未实现")); return ""
            }
            return url.absoluteString
        }
        context.setObject(resolve, forKeyedSubscript: "__resolve" as NSString)
        context.setObject(stringBlock, forKeyedSubscript: "__extract" as NSString)
        context.setObject(elementsBlock, forKeyedSubscript: "__elements" as NSString)
        context.setObject(stringsBlock, forKeyedSubscript: "__strings" as NSString)
        context.setObject(unescape, forKeyedSubscript: "__unescape" as NSString)
        context.setObject(decode, forKeyedSubscript: "__decode" as NSString)
        context.setObject(encode, forKeyedSubscript: "__encode" as NSString)
        context.evaluateScript("""
        var __parseContent=src, __parseBase=baseUrl;
        function __parseInput(content) {
          if(content===undefined || content===null)content=__parseContent;
          return {text:content && content.__html!==undefined ? content.__html : (typeof content==='string' ? content : JSON.stringify(content)),element:!!(content && content.__html!==undefined)};
        }
        function __nativeInput(rule,content) {
          if(content===undefined || content===null)content=__parseContent;
          if(!content || typeof content!=='object' || Array.isArray(content) || content.__html!==undefined)return null;
          if(/@js:|<js>|@get:|@put:|\\{\\{|\\{\\$|##/i.test(rule)){__unsupported('NativeObject 复杂提取规则尚未实现');return null;}
          var key=rule.trim().replace(/^(?:@@|@(?:CSS|Json|XPath):)/i,'').trim();
          return {value:Object.prototype.hasOwnProperty.call(content,key) ? content[key] : null};
        }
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
            statusCode:function(){return value.code;},isSuccessful:function(){return value.code>=200 && value.code<300;},
            header:function(name){return value.headers[String(name).toLowerCase()] || '';},
            headers:function(){return value.headers;},url:function(){return value.url;}};
        }
        var java = {
          getCookie:function(url,key){return __cookie(arguments.length===2?'getKey':'get',String(url),key===undefined?'':String(key));},
          get:function(key,headers){if(arguments.length===2)return __response(key,'GET','',headers);if(arguments.length!==1)throw new Error('java.get 需要变量名或 URL 与请求头');return __getVariable(String(key));},
          put:function(key,value){if(arguments.length!==2)throw new Error('java.put 需要键和值');__putVariable(String(key),String(value));return String(value);},
          ajax:function(url){if(arguments.length!==1)throw new Error('java.ajax 需要 URL');return __response(url,'AUTO','',{}).body();},
          connect:function(url,header){if(arguments.length<1 || arguments.length>2 || (header!==undefined && header!==null && typeof header!=='string'))throw new Error('java.connect 需要 URL 和可选 JSON 请求头字符串');return __response(url,header==null ? 'AUTO' : 'CONNECT','',header==null ? {} : JSON.parse(header));},
          head:function(url,headers){if(arguments.length!==2 || !headers || typeof headers!=='object' || Array.isArray(headers))throw new Error('java.head 需要 URL 和请求头对象');return __response(url,'HEAD','',headers);},
          ajaxAll:function(urls){if(!Array.isArray(urls))throw new Error('java.ajaxAll 需要 URL 数组');return urls.map(function(url){return __response(url,'AUTO','',{});});},
          post:function(url,body,headers){if(arguments.length<2 || arguments.length>3)throw new Error('java.post 需要 URL、正文及可选请求头');return __response(url,'POST',body,headers);},
          setContent:function(content,base){
            var text=content && content.__html!==undefined ? content.__html : (typeof content==='string' ? content : JSON.stringify(content));
            if(text===undefined)throw new Error('java.setContent 需要可解析内容');
            var current=base===undefined || base===null ? __parseBase : String(base);
            __parseBase=__setContent(text,current);__parseContent=content;return java;
          },
          getString:function(rule,content,isUrl){
            if(arguments.length<1 || arguments.length>3 || Array.isArray(rule) || (arguments.length===3 && typeof isUrl!=='boolean')){__unsupported('java.getString 参数签名');return '';}
            if(rule===null || rule===undefined || rule==='')return '';
            var decode=true;
            if(arguments.length===2 && typeof content==='boolean'){decode=content;content=null;}
            var native=__nativeInput(String(rule),content), text;
            if(native){
              if(native.value!==null && typeof native.value==='object'){__unsupported('NativeObject 复杂返回值尚未实现');return '';}
              text=native.value===null || native.value===undefined ? '' : String(native.value);
            }else{var input=__parseInput(content);text=__extract(String(rule),input.text,input.element,__parseBase);}
            if(decode)text=__unescape(text);
            return isUrl===true ? (text.trim() ? __resolve(text,__parseBase) : __parseBase) : text;
          },
          getStringList:function(rule,content,isUrl){
            if(arguments.length<1 || arguments.length>3 || Array.isArray(rule) || (arguments.length===3 && typeof isUrl!=='boolean')){__unsupported('java.getStringList 参数签名');return null;}
            if(rule===null || rule===undefined || rule==='')return null;
            var native=__nativeInput(String(rule),content), values;
            if(native){
              if(typeof native.value==='string')values=native.value.split('\\n');
              else if(Array.isArray(native.value)){
                if(native.value.some(function(value){return typeof value!=='string';})){__unsupported('NativeObject 非字符串列表尚未实现');return null;}
                values=Array.from(native.value);
              }else return null;
            }else{var input=__parseInput(content);values=Array.from(__strings(String(rule),input.text,input.element,__parseBase));}
            if(isUrl===true){var seen=Object.create(null);values=values.map(function(text){return __resolve(text,__parseBase);}).filter(function(url){if(!url || seen[url])return false;seen[url]=true;return true;});}
            return values;
          },
          getElements:function(rule){return __collection(__elements(String(rule),String(__parseContent),false,__parseBase).map(__element));},
          getElement:function(rule){return java.getElements(rule);},
          startBrowserAwait:function(url,title,refetch){
            if(arguments.length<1 || arguments.length>3 || (arguments.length===3 && typeof refetch!=='boolean'))throw new Error('startBrowserAwait 需要 URL、可选标题及 Boolean 重取参数');
            var value=JSON.parse(__browser(String(url),title===undefined?'网页验证':String(title),__parseBase,refetch===undefined ? true : refetch));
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
        for libraryCode in libraries {
            context.evaluateScript(libraryCode)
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
