import Foundation
import JavaScriptCore

/// Private String/NativeJavaArray interoperability inside the per-VM class scope.
enum ScriptStringArrays {
    static func install(in context: JSContext, failure: @escaping (String) -> Void) {
        var objects = 0, units = 0
        let copy: @convention(block) (JSValue) -> JSValue? = { [weak context] value in
            guard let context else { return nil }
            guard value.isString,
                  let text = JSValueToStringCopy(context.jsGlobalContextRef, value.jsValueRef, nil) else {
                context.exception = JSValue(newErrorFromMessage: "char[] 复制需要原始 JS 字符串", in: context)
                return nil
            }
            defer { JSStringRelease(text) }
            let length = JSStringGetLength(text)
            guard length <= 1048576, units + length <= 16777216, objects < 4096 else {
                failure("String 数组超过单次数量或累计对象／容量预算")
                return nil
            }
            objects += 1; units += length
            let characters = JSStringGetCharactersPtr(text)
            var exception: JSValueRef?
            guard let array = JSObjectMakeTypedArray(context.jsGlobalContextRef, kJSTypedArrayTypeUint16Array, length, &exception) else {
                failure("char[] 原生缓冲区分配失败")
                return nil
            }
            if length > 0 {
                guard let characters,
                      let bytes = JSObjectGetTypedArrayBytesPtr(context.jsGlobalContextRef, array, &exception) else {
                    failure("char[] 原生缓冲区不可用")
                    return nil
                }
                // No JSC calls while its temporary buffer pointer is in use.
                memcpy(bytes, characters, length * MemoryLayout<JSChar>.stride)
            }
            return JSValue(jsValueRef: array, in: context)
        }
        context.setObject(copy, forKeyedSubscript: "__characterArrayData" as NSString)
    }

    static let javascript = #"""
      var CharacterArrayData=__characterArrayData,characterArrays=new WeakMap(),arrayObjects=0,arrayUnits=0;
      delete globalThis.__characterArrayData;
      function arrayReserve(length){
        if(length>1048576||arrayUnits+length>16777216||arrayObjects>=4096)unsupported('String 数组超过单次数量或累计对象／容量预算');
        arrayObjects++;arrayUnits+=length;stringCost(length);
      }
      function arrayIndex(key){if(typeof key!=='string'||!/^(0|[1-9][0-9]*)$/.test(key))return null;var n=Number(key);return n<=2147483647?n:null;}
      function characterArray(value){
        arrayReserve(value.length);var data=CharacterArrayData(value);
        var identity=arrayObjects,object,target=Object.create(Array.prototype);
        var methods={equals:function(other){if(arguments.length!==1)throw new Error('char[].equals 需要一个对象');return other===object;},
          toString:function(){if(arguments.length)throw new Error('char[].toString 无参数');return JavaString('[C@'+identity.toString(16));},
          hashCode:function(){if(arguments.length)throw new Error('char[].hashCode 无参数');return identity;},
          getClass:javaGetClass('char[]'),
          wait:function(){unsupported('char[].wait／Java 线程');},notify:function(){unsupported('char[].notify／Java 线程');},notifyAll:function(){unsupported('char[].notifyAll／Java 线程');},
          toJSON:function(){stringCost(data.length);return Array.from(data,function(n){return String.fromCharCode(n);});}};
        object=new NativeProxy(target,{
          get:function(target,key){
            if(key===Symbol.toPrimitive)return function(hint){return hint==='number'?NaN:'[C@'+identity.toString(16);};
            if(key===Symbol.toStringTag)return 'JavaArray';if(key===Symbol.isConcatSpreadable)return true;
            if(key==='length')return data.length;if(Object.prototype.hasOwnProperty.call(methods,key))return methods[key];
            var index=arrayIndex(key);if(index!==null)return data[index];
            if(key in target)return target[key];if(typeof key==='symbol'||key==='__html'||key==='then')return undefined;
            throw new Error('char[] 没有成员 '+NativeString(key));
          },
          set:function(target,key,value){if(key==='length')return true;var index=arrayIndex(key);if(index===null||index>=data.length)throw new Error('char[] 索引或成员无效');data[index]=stringChar(value);return true;},
          has:function(target,key){var index=arrayIndex(key);return index===null?key==='length'||key in methods||key in target:index<data.length;},
          ownKeys:function(){return Array.from(data,function(_,i){return NativeString(i);});},
          getOwnPropertyDescriptor:function(target,key){var index=arrayIndex(key);return index!==null&&index<data.length?{configurable:true,enumerable:true,writable:true,value:data[index]}:undefined;},
          deleteProperty:function(){return true;},
          defineProperty:function(){throw new Error('char[] 不能定义成员');},
          setPrototypeOf:function(){throw new Error('char[] 不能修改原型');}
        });characterArrays.set(object,data);javaObjectAdd(object);return object;
      }
      var emptyStringArray,stringArrays=new WeakSet();
      function stringArray(data){
        var identity=arrayObjects,object,target=Object.create(Array.prototype);
        function values(){stringCost(data.length);return data.map(function(value){if(value===null)return null;var text=NativeString(value);stringCost(text.length);return text;});}
        var methods={equals:function(other){if(arguments.length!==1)throw new Error('String[].equals 需要一个对象');return other===object;},
          toString:function(){if(arguments.length)throw new Error('String[].toString 无参数');return JavaString('[Ljava.lang.String;@'+identity.toString(16));},
          hashCode:function(){if(arguments.length)throw new Error('String[].hashCode 无参数');return identity;},
          getClass:javaGetClass('String[]'),
          wait:function(){unsupported('String[].wait／Java 线程');},notify:function(){unsupported('String[].notify／Java 线程');},notifyAll:function(){unsupported('String[].notifyAll／Java 线程');},
          toJSON:values};
        object=new NativeProxy(target,{
          get:function(target,key){
            if(key===Symbol.toPrimitive)return function(hint){return hint==='number'?NaN:'[Ljava.lang.String;@'+identity.toString(16);};
            if(key===Symbol.toStringTag)return 'JavaArray';if(key===Symbol.isConcatSpreadable)return true;
            if(key==='length')return data.length;if(Object.prototype.hasOwnProperty.call(methods,key))return methods[key];
            var index=arrayIndex(key);if(index!==null)return data[index];
            if(key in target)return target[key];if(typeof key==='symbol'||key==='__html'||key==='then')return undefined;
            throw new Error('String[] 没有成员 '+NativeString(key));
          },
          set:function(target,key,value){
            if(key==='length')return true;var index=arrayIndex(key);if(index===null||index>=data.length)throw new Error('String[] 索引或成员无效');
            if(value===null)data[index]=null;else {var text=NativeString(value);stringCost(text.length);data[index]=strings.has(value)?value:JavaString(text);}return true;
          },
          has:function(target,key){var index=arrayIndex(key);return index===null?key==='length'||key in methods||key in target:index<data.length;},
          ownKeys:function(){return data.map(function(_,i){return NativeString(i);});},
          getOwnPropertyDescriptor:function(target,key){var index=arrayIndex(key);return index!==null&&index<data.length?{configurable:true,enumerable:true,writable:true,value:data[index]}:undefined;},
          deleteProperty:function(){return true;},
          defineProperty:function(){throw new Error('String[] 不能定义成员');},
          setPrototypeOf:function(){throw new Error('String[] 不能修改原型');}
        });stringArrays.add(object);javaObjectAdd(object);return object;
      }
      function stringFastSplit(value,regex,limit,range,compiled){
        regex=regexText(regex);limit=rhinoInt(limit);stringCost(value.length+regex.length);
        var meta='\\?*+[](){}^$.|',ch=regex.charAt(0),code=regex.charCodeAt(0);
        if(regex.length===1&&!highSurrogate(code)&&!lowSurrogate(code)&&meta.indexOf(ch)<0){}
        else if(regex.length===2&&ch==='\\'&&meta.indexOf(regex.charAt(1))>=0)ch=regex.charAt(1);
        else {if(compiled)return regexSplit(value,compiled,limit,range);var pattern=regexCompile(regex,0);try{return regexSplit(value,pattern,limit,range);}finally{AndroidRegex([4,regexPatterns.get(pattern).id]);}}
        if(!value.length){arrayReserve(1);return stringArray([stringResult('')]);}
        var count=0,begin=0,end,last=value.length;
        while(count+1!==limit&&(end=value.indexOf(ch,begin))>=0){count++;begin=end+1;}
        if(limit===0&&begin===last){
          if(count===last){if(!emptyStringArray){arrayReserve(0);emptyStringArray=stringArray([]);}return emptyStringArray;}
          do {begin--;}while(value.charAt(begin-1)===ch);count-=value.length-begin;last=begin;
        }
        arrayReserve(count+1);stringCost(value.length);var parts=new Array(count+1);begin=0;
        for(var i=0;i<count;i++){end=value.indexOf(ch,begin);parts[i]=range(begin,end);begin=end+1;}
        parts[count]=range(begin,last);return stringArray(parts);
      }
      function copyArray(value,chars){
        if(chars&&characterArrays.has(value))return characterArrays.get(value);
        if(!Array.isArray(value)||(chars&&value.__byteArray))throw new Error(chars?'需要 Java char[]':'需要 Java byte[]');
        if(!chars&&value.__byteArray){bytes(value);return value;}
        arrayReserve(value.length);var output=new Array(value.length);
        for(var i=0;i<value.length;i++){var n=value[i];if(chars)output[i]=stringChar(n);else {n=rhinoInt(n);if(n<-128||n>127)throw new Error('无法转换为 Java byte');output[i]=n;}}
        return output;
      }
      function arrayText(data,offset,count,high){
        offset=rhinoInt(offset);count=rhinoInt(count);if(offset<0||count<0||offset>data.length-count)throw new Error('String 数组范围无效');
        stringCost(count);if(stringUnits+count>16777216||stringObjects>=4096)unsupported('String 数组转换超过累计对象或文本预算');
        var parts=[];for(var i=offset;i<offset+count;i+=4096){var chunk=data.slice(i,Math.min(i+4096,offset+count));if(high!==undefined)chunk=chunk.map(function(n){return ((high&255)<<8)|(n&255);});parts.push(String.fromCharCode.apply(null,chunk));}return parts.join('');
      }
      function stringCopy(value,start,end,destination,offset,chars){
        start=rhinoInt(start);end=rhinoInt(end);var data=destination===null?null:copyArray(destination,chars);offset=rhinoInt(offset);
        if(chars&&data===null)throw new Error('String.getChars 目标不能为 null');
        if(start<0||end<start||end>value.length)throw new Error('String 复制源范围无效');
        if(data===null)throw new Error('String.getBytes 目标不能为 null');
        var count=end-start;if(offset<0||offset>data.length-count)throw new Error('String 复制目标范围无效');stringCost(count);
        for(var i=0;i<count;i++){var n=value.charCodeAt(start+i);data[offset+i]=chars?n:(n<<24)>>24;}
      }
      function stringEncoding(encoding){
        if(encoding===null||encoding===undefined||typeof encoding==='boolean'||typeof encoding==='number')throw new Error('String 字符集参数无效');
        var name=charset(encoding);if(!/^[a-zA-Z0-9][a-zA-Z0-9+._:-]*$/.test(name))throw new Error('String 字符集名称语法无效');
        return charsetNames[name.toLowerCase()]||name;
      }
      function stringBytes(value,encoding){
        var name='UTF-8';if(arguments.length===2){
          name=stringEncoding(encoding);var canonical=charsetNames[name.toLowerCase()];
          if(!canonical){var other=JSON.parse(__utility('strToBytes',value,name));arrayReserve(other.length);return __bytes(other);}name=canonical;
        }
        stringCost(value.length);var wide=name.indexOf('UTF-16')===0,little=name==='UTF-16LE',size=wide&&name==='UTF-16'&&value.length?2:0;
        function scan(write){
          for(var i=0;i<value.length;i++){
            var n=value.charCodeAt(i),next=value.charCodeAt(i+1),paired=highSurrogate(n)&&lowSurrogate(next);
            if(wide){if(paired){write(n>>8,n&255);i++;write(next>>8,next&255);}else {if(highSurrogate(n)||lowSurrogate(n))n=65533;write(n>>8,n&255);}}
            else {
              if(paired){n=65536+((n-55296)<<10)+next-56320;i++;}
              else if(highSurrogate(n)||lowSurrogate(n))n=63;
              if(name==='US-ASCII'||name==='ISO-8859-1')write(n<(name==='US-ASCII'?128:256)?n:63);
              else if(n<128)write(n);else if(n<2048)write(192|(n>>6),128|(n&63));else if(n<65536)write(224|(n>>12),128|((n>>6)&63),128|(n&63));else write(240|(n>>18),128|((n>>12)&63),128|((n>>6)&63),128|(n&63));
            }
          }
        }
        scan(function(){size+=arguments.length;});stringCost(value.length);arrayReserve(size);
        var output=[];function emit(n){output.push((n<<24)>>24);}
        if(name==='UTF-16'&&value.length){emit(254);emit(255);}
        scan(function(a,b,c,d){if(little){emit(b);emit(a);}else {emit(a);if(arguments.length>1)emit(b);if(arguments.length>2)emit(c);if(arguments.length>3)emit(d);}});
        return __bytes(output);
      }
    """#
}
