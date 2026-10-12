import Foundation
import JavaScriptCore
import CAndroidRegex

/// Fixed Android normalization over raw UTF-16; the callable is removed before rules run.
enum ScriptStringNormalization {
    static func install(in context: JSContext, failure: @escaping (String) -> Void) {
        var calls = 0, units = 0
        let block: @convention(block) (JSValue, JSValue) -> JSValue? = { [weak context] value, format in
            guard let context else { return nil }
            guard value.isString, format.isNumber else {
                failure("String.normalize 私有参数无效")
                return nil
            }
            let mode = format.toDouble()
            guard mode >= 0, mode <= 3, mode.rounded(.towardZero) == mode,
                  let text = JSValueToStringCopy(context.jsGlobalContextRef, value.jsValueRef, nil) else {
                failure("String.normalize 私有格式或字符串无效")
                return nil
            }
            defer { JSStringRelease(text) }
            let length = JSStringGetLength(text)
            guard calls < 4096, length <= 4194304, length <= 16777216 - units else {
                failure("String.normalize 超过调用或累计 UTF-16 容量")
                return nil
            }
            calls += 1; units += length
            let input = JSStringGetCharactersPtr(text)
            let preflight = yr_normalize(Int32(mode), input, Int32(length), nil, 0)
            guard preflight.kind == 0, preflight.value >= 0,
                  Int(preflight.value) <= 16777216 - units else {
                failure("String.normalize 固定内核或输出资源边界")
                return nil
            }
            let count = Int(preflight.value)
            units += count
            var output = [UInt16](repeating: 0, count: max(1, count))
            return output.withUnsafeMutableBufferPointer { buffer in
                let reply = yr_normalize(Int32(mode), input, Int32(length), buffer.baseAddress, preflight.value)
                guard reply.kind == 0, reply.value == preflight.value,
                      let raw = JSStringCreateWithCharacters(buffer.baseAddress, count) else {
                    failure("String.normalize 输出或原始 UTF-16 分配失败")
                    return nil
                }
                defer { JSStringRelease(raw) }
                return JSValue(jsValueRef: JSValueMakeString(context.jsGlobalContextRef, raw), in: context)
            }
        }
        context.setObject(block, forKeyedSubscript: "__nativeStringNormalize" as NSString)
    }

    static let javascript = #"""
      (function(native){
        var slice=Function.prototype.call.bind(String.prototype.slice),concat=Function.prototype.call.bind(String.prototype.concat);
        var range=RangeError,define=Object.defineProperty,prototype=String.prototype;
        var normalize={normalize(form){'use strict';
          var mode=0;
          if(form!==undefined){
            form=concat('',form);
            if(form==='NFD')mode=1;else if(form==='NFKC')mode=2;else if(form==='NFKD')mode=3;
            else if(form!=='NFC')throw new range('规范化格式必须是 NFC、NFD、NFKC 或 NFKD');
          }
          return native(slice(this,0),mode);
        }}.normalize;
        define(normalize,'length',{value:0});
        define(prototype,'normalize',{value:normalize,writable:true,enumerable:false,configurable:true});
      })(__nativeStringNormalize);
      delete globalThis.__nativeStringNormalize;
    """#
}
