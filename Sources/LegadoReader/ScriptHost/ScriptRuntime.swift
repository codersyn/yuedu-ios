import Foundation
import JavaScriptCore
import Darwin
import SwiftSoup
import LegadoImport

/// Fresh VM per evaluation. No filesystem/process host; HTTP uses a bounded context.
/// The watchdog is WebKit SPI, resolved at runtime; absence fails closed.
enum ScriptRuntime {
    enum ScriptError: Error, LocalizedError {
        case unavailable, tooLarge, executionLimit, failed(String), unsupported(String)
        var errorDescription: String? {
            switch self {
            case .unavailable: return "当前系统没有可用的脚本终止／CPU 计时接口，无法安全执行此 JS 规则。"
            case .tooLarge: return "JS 规则或返回数据超过执行限制。"
            case .executionLimit: return "JS 运行超过 0.5 秒 CPU 执行限制；本次未证明书源网站失效。"
            case .failed(let message): return "JS 执行失败：\(message)"
            case .unsupported(let message): return message
            }
        }
    }
    private typealias SetLimit = @convention(c) (JSContextGroupRef?, Double,
        (@convention(c) (JSContextRef?, UnsafeMutableRawPointer?) -> Bool)?, UnsafeMutableRawPointer?) -> Void
    private typealias ClearLimit = @convention(c) (JSContextGroupRef?) -> Void
    private final class ExecutionBudget {
        private let started: Double
        var expired = false
        init() throws { started = try Self.cpuTime() }
        private static func cpuTime() throws -> Double {
            var time = timespec()
            guard clock_gettime(CLOCK_THREAD_CPUTIME_ID, &time) == 0 else { throw ScriptError.unavailable }
            return Double(time.tv_sec) + Double(time.tv_nsec) / 1_000_000_000
        }
        func remaining() throws -> Double {
            guard !expired else { throw ScriptError.executionLimit }
            let value = 0.5 - (try Self.cpuTime() - started)
            guard value > 0 else { expired = true; throw ScriptError.executionLimit }
            return value
        }
        func check() throws { _ = try remaining() }
    }
    private static let shouldTerminate: @convention(c) (JSContextRef?, UnsafeMutableRawPointer?) -> Bool = { _, pointer in
        if let pointer { Unmanaged<ExecutionBudget>.fromOpaque(pointer).takeUnretainedValue().expired = true }
        return true
    }

    static func evaluate(_ code: String, result: Any = "", baseURL: String = "",
                         bindings: [String: Any] = [:], library: String = "", libraryLoader: ScriptLibraryLoader? = nil, variables: RuleVariables = RuleVariables(), network: ScriptNetwork? = nil, cookies: HTTPCookieStorage? = nil, interaction: ScriptInteraction? = nil,
                         reload: ((String?, String?) throws -> ReaderPage)? = nil,
                         extract: ((String, String, Bool, String) throws -> String)? = nil,
                         extractURL: ((String, String, Bool, String) throws -> String)? = nil,
                         strings: ((String, String, Bool, String) throws -> [String])? = nil,
                         elements: ((String, String, Bool, String) throws -> [String])? = nil,
                         jsonElements: ((String, String, Bool, String) throws -> Any?)? = nil,
                         preserveListCompletion: Bool = false) throws -> Any? {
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
              let clearSymbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "JSContextGroupClearExecutionTimeLimit"),
              let context = JSContext(virtualMachine: JSVirtualMachine()) else { throw ScriptError.unavailable }
        // Drain temporary ObjC wrappers while their context/VM is still alive.
        return try withExtendedLifetime(context) {
        try autoreleasepool {
        let setLimit = unsafeBitCast(symbol, to: SetLimit.self)
        let clearLimit = unsafeBitCast(clearSymbol, to: ClearLimit.self), group = JSContextGetGroup(context.jsGlobalContextRef)
        let budget = try ExecutionBudget(), retainedBudget = Unmanaged.passRetained(budget)
        defer { clearLimit(group); retainedBudget.release() }
        func enter() throws {
            setLimit(group, try budget.remaining(), shouldTerminate, retainedBudget.toOpaque())
        }
        @discardableResult func evaluateScript(_ script: String) throws -> JSValue? {
            try enter()
            let value = context.evaluateScript(script)
            try budget.check()
            return value
        }
        func call(_ function: JSValue, _ arguments: [Any]) throws -> JSValue? {
            try enter()
            let value = function.call(withArguments: arguments)
            try budget.check()
            return value
        }
        try enter()
        // Capture conversion operations before source libraries can replace globals.
        let jsonObject = context.objectForKeyedSubscript("JSON")!
        let stringify = jsonObject.objectForKeyedSubscript("stringify")!
        let parse = jsonObject.objectForKeyedSubscript("parse")!
        let responseValue = try evaluateScript("""
        (function(value){return value && typeof value.toJSON==='function' ? value.toJSON() : value;})
        """)!
        let normalizeValue = try evaluateScript("""
        (function(isArray,define){return function(value){
          function element(item){return item && item.__html!==undefined ? item.__html : item;}
          if(!isArray(value))return element(value);
          var output=[];
          output.length=value.length;
          for(var i=0;i<value.length;i++)if(i in value)
            define(output,i,{value:element(value[i]),writable:true,enumerable:true,configurable:true});
          return output;
        };})(Array.isArray,Object.defineProperty)
        """)!
        let validateTree = try evaluateScript("""
        (function(keys,isArray,create,setPrototype){return function(root){
          var stack=create(null),pending=1,count=0;
          stack[0]={value:root,depth:0};
          while(pending){
            var entry=stack[--pending],value=entry.value,depth=entry.depth;
            delete stack[pending];
            if(++count>1000000 || depth>512)throw new Error('脚本 JSON 返回值超过节点／嵌套限制');
            if(value!==null && typeof value==='object'){
              // This is a private JSON.parse clone; bridging must not execute inherited getters.
              setPrototype(value,null);
              var room=1000000-count-pending;
              if(isArray(value) && value.length>room)throw new Error('脚本 JSON 返回值超过节点限制');
              var names=keys(value);
              if(names.length>room)throw new Error('脚本 JSON 返回值超过节点限制');
              for(var i=0;i<names.length;i++)stack[pending++]={value:value[names[i]],depth:depth+1};
            }
          }
          return root;
        };})(Object.keys,Array.isArray,Object.create,Object.setPrototypeOf)
        """)!
        let listInput = result as? ScriptRuleList
        let elementInput = result as? ScriptRuleElement
        let elementHTML = try elementInput.map { try $0.element.outerHtml() }
        if let elementHTML, elementHTML.utf8.count > 8 * 1024 * 1024 { throw ScriptError.tooLarge }
        switch listInput {
        case .html(let values):
            guard values.count <= 10000, values.reduce(0, { $0 + $1.utf8.count }) <= 8 * 1024 * 1024 else { throw ScriptError.tooLarge }
            context.setObject(values, forKeyedSubscript: "result" as NSString)
        case .json(let values): context.setObject(values, forKeyedSubscript: "result" as NSString)
        case nil: context.setObject(elementHTML ?? result, forKeyedSubscript: "result" as NSString)
        }
        context.setObject(baseURL, forKeyedSubscript: "baseUrl" as NSString)
        for (name, value) in bindings { context.setObject(value, forKeyedSubscript: name as NSString) }
        var nativeError: Error?
        var hostBoundaryError: Error?
        var stateCalls = 0
        func stateBudget() throws {
            guard stateCalls < 512 else { throw ScriptError.unsupported("单次脚本变量／缓存／登录／日志宿主调用超过 512 次") }
            stateCalls += 1
        }
        let fail: (Error) -> Void = { [weak context] error in
            if ReaderFailure.classify(error) == .engine, hostBoundaryError == nil { hostBoundaryError = error }
            nativeError = error
            if let context { context.exception = JSValue(newErrorFromMessage: error.localizedDescription, in: context) }
        }
        let unsupported: @convention(block) (String) -> Void = { name in
            fail(ScriptError.unsupported("尚未实现阅读宿主 API：" + name))
        }
        context.setObject(unsupported, forKeyedSubscript: "__unsupported" as NSString)
        ScriptJavaTypes.install(in: context) { name in unsupported("Java 类／对象 " + name) }
        if bindings["src"] == nil { context.setObject(context.objectForKeyedSubscript("result"), forKeyedSubscript: "src" as NSString) }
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
        let verificationBlock: @convention(block) (String, String) -> String = { url, base in
            do {
                try stateBudget()
                guard url.utf16.count < 64 * 1024 else { throw ScriptError.unsupported("验证码图片地址超过 64 KiB") }
                guard let interaction else { throw ReaderInteractionError.unavailable }
                let image: ReaderVerificationImage
                if url.hasPrefix("data:") { image = .embedded(try ReaderVerificationImage.dataURI(url)) }
                else {
                    if url.hasPrefix("file:") || url.hasPrefix("content:") { throw ScriptError.unsupported("验证码 Android 本地图片 URI 尚未兼容") }
                    let address = base.isEmpty ? (bindings["source"] as? [String: Any])?["bookSourceUrl"] as? String ?? "" : base
                    guard let origin = URL(string: address) else { throw ReaderError.invalidURL }
                    var requestContext = RuleContext()
                    requestContext.bindings = bindings; requestContext.library = library
                    requestContext.libraryLoader = libraryLoader; requestContext.variables = variables
                    requestContext.network = network; requestContext.cookies = cookies; requestContext.interaction = interaction
                    let plan = try ReaderRequest.plan(template: url, base: origin, headers: [:], context: requestContext, field: "getVerificationCode.imageUrl")
                    var request = plan.request
                    // The original Glide fetcher always GETs AnalyzeUrl.getGlideUrl.
                    request.httpMethod = "GET"; request.httpBody = nil
                    if !plan.headerOverrides.contains("content-type") { request.setValue(nil, forHTTPHeaderField: "Content-Type") }
                    let sourceURL = (bindings["source"] as? [String: Any])?["bookSourceUrl"] as? String ?? address
                    if let source = try? SourceLink.resolve(sourceURL), let target = request.url,
                       source.scheme == target.scheme, source.host == target.host, source.port == target.port {
                        for (key, value) in try SourceHeaders.decode(interaction.headers) where !plan.headerOverrides.contains(key.lowercased()) {
                            request.setValue(value, forHTTPHeaderField: key)
                        }
                    }
                    image = .remote(request)
                }
                let start = ProcessInfo.processInfo.systemUptime
                defer { network?.excludeBrowserWait(ProcessInfo.processInfo.systemUptime - start) }
                return try interaction.verificationCode(image, storage: cookies)
            } catch { fail(error); return "" }
        }
        context.setObject(verificationBlock, forKeyedSubscript: "__verificationCode" as NSString)
        let webBlock: @convention(block) (String) -> String = { payload in
            do {
                guard payload.utf8.count <= 9 * 1024 * 1024,
                      let args = try JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [Any], args.count == 5 else {
                    throw ReaderError.unsupported("webView 参数格式或大小无效")
                }
                func optionalText(_ index: Int) throws -> String? {
                    if args[index] is NSNull { return nil }
                    guard let value = args[index] as? String else { throw ReaderError.unsupported("webView 参数需要字符串或 null") }
                    return value
                }
                let html = try optionalText(0), address = try optionalText(1), js = try optionalText(2), pattern = try optionalText(3), resource = try optionalText(4)
                guard let interaction else { throw ReaderInteractionError.unavailable }
                guard let base = URL(string: baseURL.isEmpty ? (bindings["source"] as? [String: Any])?["bookSourceUrl"] as? String ?? "" : baseURL) else { throw ReaderError.invalidURL }
                let inline = html?.isEmpty == false ? html : nil
                guard inline != nil || address?.isEmpty == false else { throw ReaderError.configuration("webView 需要 HTML 或 URL") }
                let url = try BookReader.resolve(address?.isEmpty == false ? address! : base.absoluteString, base: base)
                var request = URLRequest(url: url)
                if let source = bindings["source"] as? [String: Any], let sourceURL = source["bookSourceUrl"] as? String,
                   let origin = try? SourceLink.resolve(sourceURL), url.scheme == origin.scheme, url.host == origin.host, url.port == origin.port {
                    let headers = try ScriptHeaders.map(source: source, bindings: bindings, variables: variables, library: library,
                        loader: libraryLoader, cookies: cookies, interaction: interaction, login: true)
                    for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
                }
                return try interaction.webView(request, html: inline, options: ReaderWebOptions(javascript: js ?? "", overrideURLRegex: pattern, sourceURLRegex: resource), storage: cookies).html
            } catch { fail(error); return "" }
        }
        context.setObject(webBlock, forKeyedSubscript: "__web" as NSString)
        let userAgent: @convention(block) () -> String = {
            do {
                try stateBudget()
                if let cached = try variables.store.read("platformUA", "value", memoryOnly: true) {
                    return try ScriptStateStore.object(cached) as? String ?? ""
                }
                guard let interaction else { throw ReaderInteractionError.unavailable }
                let address = (bindings["source"] as? [String: Any])?["bookSourceUrl"] as? String ?? baseURL
                let url = try SourceLink.resolve(address)
                let page = try interaction.webView(URLRequest(url: url), html: "<!doctype html><html><body></body></html>",
                    options: ReaderWebOptions(javascript: "navigator.userAgent"), storage: cookies)
                guard !page.html.isEmpty, page.html.utf8.count <= 4096 else { throw ReaderInteractionError.invalid }
                _ = try SourceHeaders.decode(["User-Agent": page.html])
                try variables.store.write("platformUA", "value", value: ScriptStateStore.value(page.html), memoryOnly: true)
                return page.html
            } catch { fail(error); return "" }
        }
        context.setObject(userAgent, forKeyedSubscript: "__userAgent" as NSString)
        context.setObject(toastBlock, forKeyedSubscript: "__toast" as NSString)
        let getVariable: @convention(block) (String) -> String = { key in
            do { try stateBudget(); return try RuleVariables.lookup(key, bindings: bindings, variables: variables) }
            catch { fail(error); return "" }
        }
        let putVariable: @convention(block) (String, String) -> Void = { key, value in
            do { try stateBudget(); try variables.put(key, value) }
            catch { fail(error) }
        }
        context.setObject(getVariable, forKeyedSubscript: "__getVariable" as NSString)
        context.setObject(putVariable, forKeyedSubscript: "__putVariable" as NSString)
        let state: @convention(block) (String, String, String) -> String = { owner, method, payload in
            do { try stateBudget(); return try ScriptStateHost.call(owner, method, payload, variables: variables, bindings: bindings) }
            catch { fail(error); return "null" }
        }
        context.setObject(state, forKeyedSubscript: "__state" as NSString)
        let headers: @convention(block) (String, String) -> String = { method, payload in
            do {
                try stateBudget()
                guard let source = bindings["source"] as? [String: Any] else { throw ReaderError.unsupported("缺少源请求头上下文") }
                if method == "getHeaderMap" {
                    let headers = try ScriptHeaders.map(source: source, bindings: bindings, variables: variables,
                        library: library, loader: libraryLoader, cookies: cookies, interaction: interaction, login: payload == "true")
                    return String(decoding: try JSONSerialization.data(withJSONObject: headers), as: UTF8.self)
                }
                return try ScriptHeaders.call(method, payload: payload, source: source, variables: variables, cookies: cookies)
            } catch { fail(error); return "null" }
        }
        context.setObject(headers, forKeyedSubscript: "__headers" as NSString)
        let loginCode: @convention(block) () -> String = {
            let text = (bindings["source"] as? [String: Any])?["loginUrl"] as? String ?? ""
            guard text.utf8.count <= 256 * 1024 else { fail(ScriptError.tooLarge); return "" }
            if text.hasPrefix("@js:") { return String(text.dropFirst(4)) }
            if text.hasPrefix("<js>"), let range = text.range(of: "</js>", options: .backwards) { return String(text[text.index(text.startIndex, offsetBy: 4)..<range.lowerBound]) }
            return text
        }
        context.setObject(loginCode, forKeyedSubscript: "__loginCode" as NSString)
        let log: @convention(block) (String) -> Void = { text in
            do { try stateBudget(); variables.store.log(text) } catch { fail(error) }
        }
        context.setObject(log, forKeyedSubscript: "__log" as NSString)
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
        let fontHost = ScriptFontHost(cache: variables.fonts)
        let fontBlock: @convention(block) (String, String, String) -> String = { method, payload, text in
            do {
                try stateBudget()
                return try fontHost.call(method, payload: payload, text: text) { url in
                    guard let network else { throw ReaderError.unsupported("当前阶段没有字体网络上下文") }
                    var ready = RuleContext(); ready.bindings = bindings; ready.library = library
                    ready.libraryLoader = libraryLoader; ready.variables = variables; ready.network = network
                    ready.cookies = cookies; ready.interaction = interaction
                    return try network.binary(url, context: ready)
                }
            } catch { fail(error); return "null" }
        }
        context.setObject(fontBlock, forKeyedSubscript: "__font" as NSString)
        let utility: @convention(block) (String, String, String) -> String = { method, input, option in
            do { return try ScriptUtilities.call(method, input: input, option: option) }
            catch { fail(error); return "" }
        }
        context.setObject(utility, forKeyedSubscript: "__utility" as NSString)
        let chapterNumber: @convention(block) (String) -> String = { text in
            do {
                try stateBudget()
                let value = try ReaderChapterNumber.convert(text) ?? ""
                return String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]), as: UTF8.self)
            } catch { fail(error); return "null" }
        }
        context.setObject(chapterNumber, forKeyedSubscript: "__chapterNumber" as NSString)
        let htmlFormat: @convention(block) (String) -> String = { text in
            do {
                try stateBudget()
                let value = try ReaderHTMLFormat.convert(text)
                return String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]), as: UTF8.self)
            } catch { fail(error); return "null" }
        }
        context.setObject(htmlFormat, forKeyedSubscript: "__htmlFormat" as NSString)
        let chinese: @convention(block) (String, String) -> String = { method, text in
            do {
                try stateBudget()
                let value = try ReaderChinese.convert(method, text)
                return String(decoding: try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]), as: UTF8.self)
            } catch { fail(error); return "null" }
        }
        context.setObject(chinese, forKeyedSubscript: "__chinese" as NSString)
        let sourceURL: @convention(block) (String, String) -> String = { input, base in
            do {
                try stateBudget()
                let value = try ReaderSourceURL.convert(input, base: base.isEmpty ? nil : base)
                let result: [String: Any] = ["host": value.host, "origin": value.origin, "pathname": value.pathname, "parameters": value.parameters ?? (NSNull() as Any)]
                return String(decoding: try JSONSerialization.data(withJSONObject: result), as: UTF8.self)
            } catch let error as ReaderSourceURL.ParseError {
                return String(decoding: (try? JSONSerialization.data(withJSONObject: ["__javaException": error.localizedDescription])) ?? Data("null".utf8), as: UTF8.self)
            } catch { fail(error); return "null" }
        }
        context.setObject(sourceURL, forKeyedSubscript: "__sourceURL" as NSString)
        let cryptoSession = ScriptCryptoSession()
        let failCryptoBoundary: (Error) -> Void = { error in
            if hostBoundaryError == nil { hostBoundaryError = error }
            fail(error)
        }
        let crypto: @convention(block) (String, String) -> String = { method, payload in
            do { return try cryptoSession.call(method, payload) }
            catch let error as ScriptCryptoError { fail(error); return "null" }
            catch { failCryptoBoundary(error); return "null" }
        }
        context.setObject(crypto, forKeyedSubscript: "__crypto" as NSString)
        // Java cryptographic exceptions may be handled by the source's try/catch.
        // Unsupported hosts and execution budgets still stop the rule.
        let javaCrypto: @convention(block) (String, String) -> String = { method, payload in
            do { return try cryptoSession.call(method, payload) }
            catch let error as ScriptCryptoError {
                return String(decoding: (try? JSONSerialization.data(withJSONObject: ["__javaException": error.localizedDescription])) ?? Data("null".utf8), as: UTF8.self)
            }
            catch { failCryptoBoundary(error); return "null" }
        }
        context.setObject(javaCrypto, forKeyedSubscript: "__javaCrypto" as NSString)
        let javaTypesSession = ScriptJavaTypesSession()
        let javaType: @convention(block) (String, String) -> String = { method, payload in
            do { return try javaTypesSession.call(method, payload) }
            catch let error as ScriptCodecs.DecodingError {
                return String(decoding: (try? JSONSerialization.data(withJSONObject: ["__javaException": error.localizedDescription])) ?? Data("null".utf8), as: UTF8.self)
            }
            catch { failCryptoBoundary(error); return "null" }
        }
        context.setObject(javaType, forKeyedSubscript: "__javaType" as NSString)
        var reloads = 0
        let reloadResponse: @convention(block) (String) -> String = { payload in
            do {
                guard let reload else { throw ReaderError.unsupported("当前阶段没有 AnalyzeUrl.getStrResponse 请求上下文") }
                guard payload.utf8.count <= 260 * 1024, reloads < 8,
                      let args = try JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [Any], args.count == 2,
                      args.allSatisfy({ $0 is String || $0 is NSNull }) else { throw ReaderError.unsupported("登录检查重取参数或调用次数超过限制") }
                reloads += 1
                let value = try reload(args[0] as? String, args[1] as? String)
                guard value.html.utf8.count <= 8 * 1024 * 1024 else { throw ScriptError.tooLarge }
                return String(decoding: try JSONSerialization.data(withJSONObject: ScriptResponse.value(value)), as: UTF8.self)
            } catch { fail(error); return "null" }
        }
        context.setObject(reloadResponse, forKeyedSubscript: "__reloadResponse" as NSString)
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
        func listJSON(_ values: [String]) throws -> String {
            String(decoding: try JSONSerialization.data(withJSONObject: values), as: UTF8.self)
        }
        // ObjC NSArray conversion can crash JSC when a host callback exhausts its
        // CPU deadline. Return a scalar and decode inside the guarded JS entry.
        let elementsBlock: @convention(block) (String, String, Bool, String) -> String = { rule, html, element, base in
            do {
                guard let elements else { throw ScriptError.failed("当前阶段没有 java.getElements 解析上下文") }
                return try listJSON(elements(rule, html, element, base))
            } catch {
                fail(error)
                return "[]"
            }
        }
        let stringsBlock: @convention(block) (String, String, Bool, String) -> String = { rule, text, element, base in
            do {
                guard text.utf8.count <= 8 * 1024 * 1024, rule.utf8.count <= 32 * 1024 else { throw ScriptError.tooLarge }
                if let strings { return try listJSON(strings(rule, text, element, base)) }
                guard let extract else { throw ScriptError.unsupported("当前阶段没有字符串列表解析上下文") }
                let value = try extract(rule, text, element, base)
                return try listJSON(value.isEmpty ? [] : value.components(separatedBy: "\n"))
            } catch { fail(error); return "[]" }
        }
        let unescape: @convention(block) (String) -> String = { text in
            do { return try HTML4Entities.unescape(text) }
            catch { fail(error); return "" }
        }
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
        let urlStringBlock: @convention(block) (String, String, Bool, String) -> String = { rule, html, element, base in
            do {
                guard html.utf8.count <= 8 * 1024 * 1024, rule.utf8.count <= 32 * 1024 else { throw ScriptError.tooLarge }
                guard let extractURL else { throw ScriptError.unsupported("当前阶段没有 URL 字符串解析上下文") }
                return try extractURL(rule, html, element, base)
            } catch { fail(error); return "" }
        }
        context.setObject(urlStringBlock, forKeyedSubscript: "__extractURL" as NSString)
        context.setObject(elementsBlock, forKeyedSubscript: "__elements" as NSString)
        let getElementsBlock: @convention(block) (String, String, Bool, String) -> String = { rule, html, element, base in
            do {
                if let jsonElements, let values = try jsonElements(rule, html, element, base) {
                    let data = try JSONSerialization.data(withJSONObject: ["kind": "json", "values": values])
                    guard data.count <= 8 * 1024 * 1024 else { throw ScriptError.tooLarge }
                    return String(decoding: data, as: UTF8.self)
                }
                guard let elements else { throw ScriptError.failed("当前阶段没有 java.getElements 解析上下文") }
                let data = try JSONSerialization.data(withJSONObject: ["kind": "html", "values": try elements(rule, html, element, base)])
                guard data.count <= 8 * 1024 * 1024 else { throw ScriptError.tooLarge }
                return String(decoding: data, as: UTF8.self)
            } catch {
                fail(error)
                return "{\"kind\":\"html\",\"values\":[]}"
            }
        }
        context.setObject(getElementsBlock, forKeyedSubscript: "__getElements" as NSString)
        var documentNodes: [String: Element] = [:]
        var documentIdentities: [ObjectIdentifier: String] = [:]
        var documentBytes = 0
        func documentKey(_ node: Element) throws -> String {
            let identity = ObjectIdentifier(node)
            if let key = documentIdentities[identity] { return key }
            guard documentNodes.count < 20000 else { throw ScriptError.tooLarge }
            let key = String(documentNodes.count)
            documentNodes[key] = node; documentIdentities[identity] = key
            return key
        }
        let parseDocument: @convention(block) (String, String) -> String = { html, base in
            do {
                try stateBudget(); try budget.check()
                let bytes = html.utf8.count
                guard bytes <= 8 * 1024 * 1024 - documentBytes, base.utf8.count <= 65536 else { throw ScriptError.tooLarge }
                let document = try SwiftSoup.parse(html, base), text = try document.outerHtml()
                guard text.utf8.count <= 8 * 1024 * 1024 else { throw ScriptError.tooLarge }
                documentBytes += bytes
                let data = try JSONSerialization.data(withJSONObject: ["html": text, "key": try documentKey(document)])
                try budget.check()
                return String(decoding: data, as: UTF8.self)
            } catch { fail(error); return "null" }
        }
        context.setObject(parseDocument, forKeyedSubscript: "__parseDocument" as NSString)
        let documentValue: @convention(block) (String, String, String, Bool, String) -> String = { operation, argument, html, element, base in
            do {
                try stateBudget(); try budget.check()
                guard html.utf8.count <= 8 * 1024 * 1024, argument.utf8.count <= 32 * 1024,
                      base.utf8.count <= 65536 else { throw ScriptError.tooLarge }
                guard let root = documentNodes[html] else { throw ScriptError.unsupported("Jsoup 文档节点不属于当前脚本") }
                let value: Any
                switch operation {
                case "text": value = try root.text()
                case "ownText": value = root.ownText()
                case "html": value = try root.html()
                case "attr": value = try root.attr(argument)
                case "hasClass": value = root.hasClass(argument)
                case "parent":
                    if let parent = root.parent() {
                        value = ["html": try parent.outerHtml(), "key": try documentKey(parent)]
                    } else { value = NSNull() }
                case "select":
                    let selected = try root.select(argument).array()
                    guard selected.count <= 10000 else { throw ScriptError.tooLarge }
                    var rows: [[String: String]] = [], bytes = 0
                    for node in selected {
                        try budget.check()
                        let text = try node.outerHtml(), count = text.utf8.count
                        guard count <= 8 * 1024 * 1024 - bytes else { throw ScriptError.tooLarge }
                        bytes += count; rows.append(["html": text, "key": try documentKey(node)])
                    }
                    value = rows
                default: throw ScriptError.unsupported("Jsoup 文档操作尚未实现")
                }
                let data = try JSONSerialization.data(withJSONObject: ["value": value])
                guard data.count <= 8 * 1024 * 1024 else { throw ScriptError.tooLarge }
                try budget.check()
                return String(decoding: data, as: UTF8.self)
            } catch { fail(error); return "{\"value\":null}" }
        }
        context.setObject(documentValue, forKeyedSubscript: "__documentValue" as NSString)
        context.setObject(stringsBlock, forKeyedSubscript: "__strings" as NSString)
        context.setObject(unescape, forKeyedSubscript: "__unescape" as NSString)
        try evaluateScript("""
        (function(parse,elements,getElements,strings,documentValue,parseDocument){
          globalThis.__elements=function(rule,html,element,base){return parse(elements(rule,html,element,base));};
          globalThis.__getElements=function(rule,html,element,base){return parse(getElements(rule,html,element,base));};
          globalThis.__strings=function(rule,text,element,base){return parse(strings(rule,text,element,base));};
          globalThis.__documentValue=function(operation,argument,html,element,base){return parse(documentValue(operation,argument,html,element,base)).value;};
          globalThis.__parseDocument=function(html,base){return parse(parseDocument(html,base));};
        })(JSON.parse,__elements,__getElements,__strings,__documentValue,__parseDocument);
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
        function __element(html,base,document,standalone) {
          if(typeof base!=='string')base=__parseBase;
          var element=!document;
          var value={__html:html, text:function(){return standalone!==undefined?__documentValue('text','',standalone,element,base):__extract('text',html,element,base);},
            ownText:function(){return standalone!==undefined?__documentValue('ownText','',standalone,element,base):__extract('ownText',html,element,base);},
            html:function(){return standalone!==undefined?__documentValue('html','',standalone,element,base):__extract('html',html,element,base);},
            outerHtml:function(){return html;},
            attr:function(name){return standalone!==undefined?__documentValue('attr',String(name),standalone,element,base):__extract('@'+name,html,element,base);},
            hasClass:function(name){return standalone!==undefined?!!__documentValue('hasClass',String(name),standalone,element,base):(' '+String(this.attr('class'))+' ').indexOf(' '+String(name)+' ')>=0;},
            select:function(rule){var values=standalone!==undefined?__documentValue('select',String(rule),standalone,element,base):__elements(rule,html,element,base);return __collection(values.map(function(value){return standalone!==undefined?__element(value.html,base,false,value.key):__element(value,base);}));},
            parent:function(){if(standalone===undefined)return null;var p=__documentValue('parent','',standalone,element,base);return p?__element(p.html,base,false,p.key):null;},
            parentNode:function(){return this.parent();},
            toString:function(){return html;}};
          if(standalone!==undefined)Object.defineProperty(value,'__documentKey',{value:standalone});
          return value;
        }
        function __elementString(html,base,key) {
          if(typeof base!=='string')base=__parseBase;
          var s=new String(html), wrapper=__element(html,base,false,key);
          Object.defineProperties(s,{
            __html:{value:html},
            __documentKey:{value:key},
            text:{value:function(){return wrapper.text();}},
            ownText:{value:function(){return wrapper.ownText();}},
            html:{value:function(){return wrapper.html();}},
            outerHtml:{value:function(){return html;}},
            attr:{value:function(name){return wrapper.attr(name);}},
            hasClass:{value:function(name){return wrapper.hasClass(name);}},
            select:{value:function(rule){return wrapper.select(rule);}},
            parent:{value:function(){return wrapper.parent();}},
            parentNode:{value:function(){return wrapper.parentNode();}},
            toString:{value:function(){return html;}},
            valueOf:{value:function(){return html;}}
          });
          return s;
        }
        function __document(html,base){var value=__parseDocument(html,base);return __element(value.html,base,true,value.key);}
        function __list(values) {
          Object.defineProperty(values,'toArray',{value:function(){
            if(arguments.length){__unsupported('集合 toArray 有参重载尚未实现');return [];}
            return this.slice();
          }});
          return values;
        }
        function __collection(elements) {
          Object.defineProperties(elements, {
            text:{value:function(){return this.map(function(e){return e.text();}).join(' ');}},
            html:{value:function(){return this.map(function(e){return e.html();}).join('\\n');}},
            outerHtml:{value:function(){return this.map(function(e){return e.outerHtml();}).join('\\n');}},
            attr:{value:function(name){return this.length ? this[0].attr(name) : '';}},
            hasClass:{value:function(name){var target=String(name);return this.some(function(e){return e.hasClass(target);});}},
            select:{value:function(rule){var found=[],keys=Object.create(null);this.forEach(function(element){
              if(element.__documentKey===undefined){__unsupported('规则元素集合的 select 尚未实现');return;}
              element.select(rule).forEach(function(value){var key=value.__documentKey;if(!keys[key]){keys[key]=true;found.push(value);}});
            });return __collection(found);}},
            parent:{value:function(){return this.length ? this[0].parent() : null;}},
            parentNode:{value:function(){return this.length ? this[0].parentNode() : null;}},
            toString:{value:function(){return this.map(String).join('\\n');}}
          });
          return __list(elements);
        }
        function __response(url,method,body,headers) {
          var value=JSON.parse(__network(String(url),method,String(body),JSON.stringify(headers || {}),__parseBase));
          return __wrapResponse(value);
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
            }else{var input=__parseInput(content);text=(isUrl===true ? __extractURL : __extract)(String(rule),input.text,input.element,__parseBase);}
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
          getElements:function(rule){
            var input=__parseInput(null);
            var res=__getElements(String(rule),input.text,input.element,__parseBase);
            if(res && res.kind==='json')return __list(res.values);
            return __collection((res ? res.values : []).map(function(html){return __element(html);}));
          },
          getElement:function(rule){return java.getElements(rule);},
          startBrowserAwait:function(url,title,refetch){
            if(arguments.length<1 || arguments.length>3 || (arguments.length===3 && typeof refetch!=='boolean'))throw new Error('startBrowserAwait 需要 URL、可选标题及 Boolean 重取参数');
            var value=JSON.parse(__browser(String(url),title===undefined?'网页验证':String(title),__parseBase,refetch===undefined ? true : refetch));
            return {url:value.url,body:function(){return value.body;},urlString:function(){return value.url;},
              code:function(){return value.code;},statusCode:function(){return value.code;},
              isSuccessful:function(){return value.code>=200 && value.code<300;},headers:function(){return value.headers;}};
          },
          getVerificationCode:function(url){
            if(arguments.length!==1 || typeof url!=='string')throw new Error('getVerificationCode 需要图片地址字符串');
            return __verificationCode(url,__parseBase);
          },
          toast:function(text){if(arguments.length!==1)throw new Error('java.toast 需要提示文本');__toast(String(text));},
          longToast:function(text){if(arguments.length!==1)throw new Error('java.longToast 需要提示文本');__toast(String(text));},
          webView:function(html,url,js){if(arguments.length!==3)throw new Error('webView 需要 HTML、URL 和 JS 三个参数');return __web(JSON.stringify([html,url,js,null,null]));},
          webViewGetSource:function(html,url,js,pattern){if(arguments.length!==4 || typeof pattern!=='string' || !pattern)throw new Error('webViewGetSource 需要 HTML、URL、JS 和资源正则');return __web(JSON.stringify([html,url,js,null,pattern]));},
          webViewGetOverrideUrl:function(html,url,js,pattern){if(arguments.length!==4 || typeof pattern!=='string' || !pattern)throw new Error('webViewGetOverrideUrl 需要 HTML、URL、JS 和跳转正则');return __web(JSON.stringify([html,url,js,pattern,null]));},
          getWebViewUA:function(){if(arguments.length!==0)throw new Error('getWebViewUA 不接收参数');return __userAgent();},
          getUserAgent:function(){return java.getWebViewUA();},
          log:function(value){__log(String(value));return value;},
          bytesToStr:function(bytes,charset){if(!Array.isArray(bytes))throw new Error('bytesToStr 需要字节数组');return JSON.parse(__utility('bytesToStr',JSON.stringify(bytes),charset===undefined ? '' : String(charset)));},
          encodeURI:function(text,charset){if(arguments.length<1 || arguments.length>2 || (charset!==undefined && typeof charset!=='string'))throw new Error('encodeURI 需要文本及可选字符集');return JSON.parse(__utility('encodeURI',String(text),charset===undefined ? 'UTF-8' : charset));},
          encodeURIComponent:function(text){return encodeURIComponent(String(text));},
          timeFormatUTC:function(time,format,offset){if(arguments.length!==3)throw new Error('timeFormatUTC 需要时间、格式及毫秒偏移');return JSON.parse(__utility('timeFormatUTC',String(time),JSON.stringify([format,offset])));},
          base64Decode:function(text,option){
            if(arguments.length<1 || arguments.length>2 || (option!==undefined && typeof option!=='number' && typeof option!=='string'))throw new Error('base64Decode 需要文本及可选字符集或数值 flags');
            if(text===null)return null;
            var settings=typeof option==='number' ? {flags:option} : (typeof option==='string' ? {charset:option} : {});
            return JSON.parse(__utility('base64Decode',String(text),JSON.stringify(settings)));
          },
          base64DecodeToByteArray:function(text,flags){
            if(arguments.length<1 || arguments.length>2 || (flags!==undefined && typeof flags!=='number'))throw new Error('base64DecodeToByteArray 需要文本及可选数值 flags');
            if(text===null || String(text).trim()==='')return null;
            return __bytes(JSON.parse(__utility('base64DecodeToByteArray',String(text),JSON.stringify({flags:flags===undefined ? 0 : flags}))));
          },
          base64Encode:function(text,flags){
            if(arguments.length<1 || arguments.length>2 || (flags!==undefined && typeof flags!=='number') || text===null)throw new Error('base64Encode 需要文本及可选数值 flags');
            return JSON.parse(__utility('base64Encode',String(text),JSON.stringify({flags:flags===undefined ? 2 : flags})));
          }
        };
        var cookie = {
          get:function(url){return __cookie('get',String(url),'');},
          getCookie:function(url){return this.get(url);},
          getKey:function(url,key){return __cookie('getKey',String(url),String(key));},
          set:function(url,value){__cookie('set',String(url),String(value));},
          setCookie:function(url,value){this.set(url,value);},
          replaceCookie:function(url,value){__cookie('replace',String(url),String(value));},
          remove:function(url){__cookie('remove',String(url),'');},
          removeCookie:function(url){this.remove(url);}
        };
        function __stateCall(owner,method,args){return JSON.parse(__state(owner,method,JSON.stringify(Array.from(args))));}
        [['source',['getKey','getTag','getSource','get','put','getVariable','setVariable']],
         ['book',['getVariable','putVariable','get','put']],['chapter',['getVariable','putVariable']]].forEach(function(entry){
          var owner=entry[0], target=globalThis[owner];
          if(target && typeof target==='object')entry[1].forEach(function(method){target[method]=function(){return __stateCall(owner,method,arguments);};});
        });
        if(typeof source==='object' && source!==null)source.setVariable=function(value){__stateCall('source','setVariable',[value]);};
        if(typeof book==='object' && book!==null)book.put=function(value){__stateCall('book','put',[value]);};
        if(typeof source==='object' && source!==null){
          source.getSource=function(){return source;};
          ['removeLoginHeader','removeLoginInfo'].forEach(function(method){source[method]=function(){__headers(method,'');};});
          source.putLoginHeader=function(value){__headers('putLoginHeader',String(value));};
          source.putLoginInfo=function(value){return JSON.parse(__headers('putLoginInfo',String(value)));};
          source.login=function(){var code=__loginCode();if(!code.trim())return;eval(code);if(typeof login!=='function')throw new Error('Function login not implements!!!');login.apply(source);};
          java.getSource=function(){return source;};
        }
        function __bytes(value){Object.defineProperty(value,'__byteArray',{value:true});return value;}
        var cache={};
        ['get','getInt','getLong','getDouble','getFloat','getFile','getMemory','getFromMemory','delete','deleteMemory','deleteFile'].forEach(function(method){
          cache[method]=function(){return __stateCall('cache',method,arguments);};
        });
        cache.getByteArray=function(key){var value=__stateCall('cache','getByteArray',[String(key)]);return value===null ? null : __bytes(value);};
        ['delete','deleteMemory','deleteFile'].forEach(function(method){cache[method]=function(key){__stateCall('cache',method,[String(key)]);};});
        ['getMemory','getFromMemory'].forEach(function(method){cache[method]=function(key){var value=__stateCall('cache',method,[String(key)]);return value===null ? null : (value.kind==='bytes' ? __bytes(value.value) : value.value);};});
        cache.putFile=function(key,value,seconds){__stateCall('cache','putFile',[String(key),String(value),seconds===undefined ? 0 : seconds]);};
        cache.put=function(key,value,seconds){
          var kind=value && value.__byteArray ? 'bytes' : 'string';
          if(value===undefined || typeof value==='function')throw new Error('缓存值需要可序列化数据');
          __stateCall('cache','put',[String(key),kind,kind==='bytes' ? value : String(value),seconds===undefined ? 0 : seconds,value]);
        };
        cache.putMemory=function(key,value){
          if(value===undefined || typeof value==='function')throw new Error('内存缓存值需要可序列化数据');
          var kind=value && value.__byteArray ? 'bytes' : 'json';
          __stateCall('cache','putMemory',[String(key),kind,value]);
        };
        ['md5Encode','md5Encode16','hexEncodeToString','hexDecodeToString','hexDecodeToByteArray',
         'strToBytes','timeFormat','randomUUID'].forEach(function(method){
          java[method]=function(input,option){var value=JSON.parse(__utility(method,String(input===undefined?'':input),option===undefined?'':String(option)));return /ByteArray$|^strToBytes$/.test(method) ? __bytes(value) : value;};
        });
        ['aesBase64Decode','aesBase64DecodeToString'].forEach(function(method){
          java[method]=function(data,key,transformation,iv){var value=JSON.parse(__utility(method,String(data),JSON.stringify([String(key),String(transformation || 'AES'),String(iv || '')])));return method==='aesBase64Decode' ? __bytes(value) : value;};
        });
        ['digestHex','digestBase64Str','HMacHex','HMacBase64'].forEach(function(method){
          java[method]=function(data,algorithm,key){
            var keyed=method.indexOf('HMac')===0;
            if(arguments.length!==(keyed?3:2) || typeof algorithm!=='string' || (keyed && typeof key!=='string'))throw new Error('摘要／HMac 参数签名无效');
            return JSON.parse(__utility(method,String(data),JSON.stringify(keyed ? [algorithm,key] : [algorithm])));
          };
        });
        """)
        try budget.check()
        if let listInput {
            switch listInput {
            case .html: try evaluateScript("result=__collection(result.map(function(html){return __element(html);}));")
            case .json: try evaluateScript("result=__list(result);Object.defineProperty(result,'toString',{value:function(){return JSON.stringify(this);}});")
            }
        } else if let elementInput, let elementHTML, let makeElementString = context.objectForKeyedSubscript("__elementString") {
            let key = try documentKey(elementInput.element)
            let wrapped = try call(makeElementString, [elementHTML, baseURL, key])
            context.setObject(wrapped, forKeyedSubscript: "result" as NSString)
        }
        guard context.exception == nil else { throw ScriptError.failed(context.exception.toString() ?? "初始化失败") }
        guard let initializeMaps = try evaluateScript(ScriptMaps.javascript) else { throw ScriptError.failed("Map 宿主初始化失败") }
        try evaluateScript(ScriptCryptoSession.javascript)
        try budget.check()
        if context.exception != nil { throw ScriptError.failed("加密宿主初始化失败") }
        guard let javaObjectWrapper = try evaluateScript(ScriptJavaTypes.javascript) else { throw ScriptError.failed("Java 类型宿主初始化失败") }
        try budget.check()
        if context.exception != nil { throw ScriptError.failed("Java 类型宿主初始化失败") }
        guard let mapFactory = try call(initializeMaps, [javaObjectWrapper]),
              let initializeSourceMaps = try evaluateScript("""
        (function(map,headers){
          if(typeof source!=='object'||source===null)return;
          var parse=JSON.parse;
          source.getHeaderMap=function(login){if(login!==undefined&&typeof login!=='boolean')throw new Error('getHeaderMap 参数需要 Boolean');return map(parse(headers('getHeaderMap',login===true?'true':'false')),'hash');};
          ['getLoginHeader','getLoginHeaderMap','getLoginInfo','getLoginInfoMap'].forEach(function(method){source[method]=function(){var value=parse(headers(method,''));return /Map$/.test(method)?map(value):value;};});
        })
        """) else { throw ScriptError.failed("Map 方法初始化失败") }
        _ = try call(initializeSourceMaps, [mapFactory, context.objectForKeyedSubscript("__headers")!])
        if bindings["__loginForm"] as? Bool == true {
            let form = try call(mapFactory, [context.objectForKeyedSubscript("result")!, "hash"])
            context.setObject(form, forKeyedSubscript: "result" as NSString)
        }
        try evaluateScript(ReaderChapterNumber.javascript)
        try budget.check()
        if context.exception != nil { throw ScriptError.failed("章节数字宿主初始化失败") }
        try evaluateScript(ReaderHTMLFormat.javascript)
        try budget.check()
        if context.exception != nil { throw ScriptError.failed("HTML 格式化宿主初始化失败") }
        try evaluateScript(ReaderChinese.javascript)
        try budget.check()
        if context.exception != nil { throw ScriptError.failed("繁简转换宿主初始化失败") }
        guard let initializeURL = try evaluateScript(ReaderSourceURL.javascript) else { throw ScriptError.failed("URL 宿主初始化失败") }
        _ = try call(initializeURL, [javaObjectWrapper])
        try budget.check()
        if context.exception != nil { throw ScriptError.failed("URL 宿主初始化失败") }
        try evaluateScript(ScriptFontHost.javascript)
        try budget.check()
        if context.exception != nil { throw ScriptError.failed("字体宿主初始化失败") }
        try evaluateScript(ScriptResponse.javascript + """
        java.getStrResponse=function(js,regex){return __wrapResponse(JSON.parse(__reloadResponse(JSON.stringify([js===undefined?null:js,regex===undefined?null:regex]))));};
        """)
        if bindings["__checkResponse"] as? Bool == true { try evaluateScript("result=__wrapResponse(result);") }
        let missing = ScriptCapabilities.unavailable.mapValues { Array($0).sorted() }
        let inventory = String(decoding: try JSONSerialization.data(withJSONObject: missing, options: [.sortedKeys]), as: UTF8.self)
        try evaluateScript("""
        Object.entries(\(inventory)).forEach(function(entry){
          var owner=entry[0], target=globalThis[owner];
          if(target===undefined && owner==='cache') target=globalThis.cache={};
          if(!target) return;
          entry[1].forEach(function(name){if(target[name]===undefined)target[name]=function(){__unsupported(owner+'.'+name);};});
        });
        """)
        let inherited = String(decoding: try JSONSerialization.data(withJSONObject: ScriptCapabilities.extensionSupported.sorted()), as: UTF8.self)
        try evaluateScript("if(typeof source==='object' && source!==null)\(inherited).forEach(function(method){source[method]=java[method];});")
        for libraryCode in libraries {
            try evaluateScript(libraryCode)
            if let hostBoundaryError { throw hostBoundaryError }
            try budget.check()
            if let exception = context.exception {
                if let nativeError, exception.toString() == "Error: " + nativeError.localizedDescription { throw nativeError }
                throw ScriptError.failed(exception.toString() ?? "jsLib 执行失败")
            }
        }
        let executableCode = try ScriptCompletion.prepare(code, preserveListCompletion: preserveListCompletion) { parser, operation in
            let parserGroup = JSContextGetGroup(parser.jsGlobalContextRef)
            setLimit(parserGroup, try budget.remaining(), shouldTerminate, retainedBudget.toOpaque())
            defer { clearLimit(parserGroup) }
            let result = operation()
            try budget.check()
            return result
        }
        let value = try evaluateScript(executableCode)
        if let hostBoundaryError { throw hostBoundaryError }
        try budget.check()
        if let exception = context.exception {
            if let nativeError, exception.toString() == "Error: " + nativeError.localizedDescription { throw nativeError }
            throw ScriptError.failed(String((exception.toString() ?? "未知错误").prefix(300)))
        }
        guard let value, !value.isUndefined, !value.isNull else { return nil }
        // Normalize JS element wrappers so list rules can feed the native pipeline.
        var converted = value
        if bindings["__checkResponse"] as? Bool == true {
            let response = try call(responseValue, [converted])
            if let hostBoundaryError { throw hostBoundaryError }
            try budget.check()
            if let exception = context.exception { throw ScriptError.failed(exception.toString() ?? "登录响应转换失败") }
            guard let response else { throw ScriptError.failed("登录响应转换失败") }
            converted = response
        }
        let normalized = try call(normalizeValue, [converted])
        if let hostBoundaryError { throw hostBoundaryError }
        try budget.check()
        if let exception = context.exception { throw ScriptError.failed(exception.toString() ?? "结果转换失败") }
        guard let normalized else { throw ScriptError.failed("结果转换失败") }
        let encoded = try call(stringify, [normalized])
        if let hostBoundaryError { throw hostBoundaryError }
        try budget.check()
        if let exception = context.exception { throw ScriptError.failed(exception.toString() ?? "JSON 转换失败") }
        guard let encoded, let json = encoded.toString(), json.utf8.count <= 8 * 1024 * 1024 else { throw ScriptError.tooLarge }
        // Foundation's JSON readers strip U+FEFF at the start of strings, even when escaped.
        // Reparse the bounded JSON with JSC, then bridge a checked plain-data tree.
        let tree = try call(parse, [encoded])
        try budget.check()
        if let exception = context.exception { throw ScriptError.failed(exception.toString() ?? "JSON 解析失败") }
        guard let tree else { throw ScriptError.failed("JSON 解析失败") }
        _ = try call(validateTree, [tree])
        if let hostBoundaryError { throw hostBoundaryError }
        try budget.check()
        if context.exception != nil { throw ScriptError.tooLarge }
        let output = tree.toObject()
        try budget.check()
        return output
        }
        }
    }
}
