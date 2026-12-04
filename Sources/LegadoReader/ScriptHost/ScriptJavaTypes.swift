import Foundation
import JavaScriptCore

/// Explicit Java class adapters. They expose no Java VM, file access, processes or reflection.
enum ScriptJavaTypes {
    static func install(in context: JSContext, failure: @escaping (String) -> Void) {
        ScriptStringArrays.install(in: context, failure: failure)
        ScriptAndroidRegex.install(in: context, failure: failure)
    }
    static let javascript = #"""
    (function(){
      var NativeString=String,NativeProxy=Proxy,construct=Reflect.construct,readerApply=Reflect.apply,classes=Object.create(null),packages=Object.create(null),strings=new WeakMap(),keys=new WeakMap(),keySpecs=new WeakMap(),encodedSpecs=new WeakMap(),params=new WeakMap();
      var signatureObjects=new Map(),signatureIDs=new WeakMap(),integers=new WeakMap(),integerCache=Object.create(null),integerObjects=0;
      var cipherObjects=new Map(),cipherModes=new WeakMap(),algorithmParameters=new WeakMap();
      var mgfSpecs=new WeakMap(),pSources=new WeakMap(),oaepSpecs=new WeakMap(),parameterMGF=new WeakMap();
      var charsets=new WeakMap(),charsetNames=Object.create(null),charsetObjects=Object.create(null);
      var stringObjects=0,stringUnits=0,stringWork=0,emptyString;
      var javaObjectSet=new WeakSet(),javaObjectHas=WeakSet.prototype.has.bind(javaObjectSet),javaObjectAdd=WeakSet.prototype.add.bind(javaObjectSet);
      var javaOwners=new WeakMap(),javaOwnerGet=WeakMap.prototype.get.bind(javaOwners),javaOwnerSet=WeakMap.prototype.set.bind(javaOwners);
      var readerProxies=new WeakSet(),readerProxyHas=WeakSet.prototype.has.bind(readerProxies),readerProxyAdd=WeakSet.prototype.add.bind(readerProxies),readerProxyTypeError=TypeError;
      var javaMethodCache=Object.create(null),javaPrototype=Object.getPrototypeOf,javaDefine=Object.defineProperty,JavaError=Error;
      var factoryOwners=new WeakMap(),factoryOwnerGet=WeakMap.prototype.get.bind(factoryOwners),factoryOwnerSet=WeakMap.prototype.set.bind(factoryOwners);
      var parameterObjectHas=WeakMap.prototype.has.bind(algorithmParameters),classMethodCache=Object.create(null);
      var readerKeyHas=WeakMap.prototype.has.bind(keys),readerArrayIsArray=Array.isArray;
      var readerKeyProbe={},readerKeyPrototypes=[Date.prototype,Map.prototype,Set.prototype,WeakMap.prototype,WeakSet.prototype,
        Error.prototype,TypeError.prototype,RangeError.prototype,SyntaxError.prototype,ReferenceError.prototype,URIError.prototype,EvalError.prototype];
      function readerKeySlot(fn){return Function.prototype.call.bind(fn);}
      function readerKeyGetter(prototype,name){return readerKeySlot(Object.getOwnPropertyDescriptor(prototype,name).get);}
      var readerKeySlots=[readerKeySlot(Date.prototype.getTime),readerKeyGetter(RegExp.prototype,'source'),
        readerKeySlot(String.prototype.valueOf),readerKeySlot(Number.prototype.valueOf),readerKeySlot(Boolean.prototype.valueOf),readerKeySlot(Symbol.prototype.valueOf),
        readerKeyGetter(Map.prototype,'size'),readerKeyGetter(Set.prototype,'size'),readerKeySlot(WeakMap.prototype.has),readerKeySlot(WeakSet.prototype.has),
        readerKeyGetter(ArrayBuffer.prototype,'byteLength'),readerKeyGetter(DataView.prototype,'byteLength'),readerKeyGetter(Object.getPrototypeOf(Uint8Array.prototype),'length')];
      var readerProxySymbolValueOf=readerKeySlot(Symbol.prototype.valueOf);
      var readerJavaStringPrimitive=Symbol.toPrimitive,readerJavaStringSet=Reflect.set;
      var readerErrorIsError=typeof Error.isError==='function'?Error.isError:null,readerPromiseIsPromise=typeof Promise.isPromise==='function'?Promise.isPromise:null;
      function readerNativeKeyObject(value){
        if((readerErrorIsError&&readerErrorIsError(value))||(readerPromiseIsPromise&&readerPromiseIsPromise(value)))return true;
        for(var i=0;i<readerKeyPrototypes.length;i++)if(value===readerKeyPrototypes[i])return true;
        for(var j=0;j<readerKeySlots.length;j++){try{if(readerKeySlots[j](value,readerKeyProbe)!==undefined)return true;}catch(error){}}
        return false;
      }
      function javaAccessError(){var error=new JavaError('Java 对象方法参数、接收者或赋值无效');javaDefine(error,'name',{value:'InternalError',writable:true,configurable:true});throw error;}
      function javaGetClass(owner){if(javaMethodCache[owner])return javaMethodCache[owner];return javaMethodCache[owner]=function(){'use strict';
        if(new.target||arguments.length)javaAccessError();var receiver=this;
        while(receiver!==null&&(typeof receiver==='object'||typeof receiver==='function')){if(javaObjectHas(receiver))return null;receiver=javaPrototype(receiver);}
        javaAccessError();
      };}
      function javaObject(object,owner,mapAccess){if(javaObjectHas(object))return object;javaObjectAdd(object);javaOwnerSet(object,owner);if(!mapAccess)javaDefine(object,'getClass',{get:function(){return javaGetClass(owner);},set:javaAccessError});return object;}
      function readerClassArgument(value,method,arity,expectedArity,key,receiver,owner){
        if(arity!==expectedArity)javaAccessError();
        if(value!==null&&!(typeof value==='function'&&javaObjectHas(value)))javaAccessError();
        if(expectedArity===2&&key!==null&&!readerKeyHas(key)&&(typeof key!=='object'||javaObjectHas(key)||readerProxyHas(key)||readerArrayIsArray(key)||readerNativeKeyObject(key)))javaAccessError();
        classMethodReceiver(receiver,owner);
        var error=new JavaError(method+' 的 Class 参数按原阅读包装无法转换');
        javaDefine(error,'name',{value:'JavaException',writable:true,configurable:true});throw error;
      }
      function classMethodReceiver(receiver,owner){
        while(receiver!==null&&(typeof receiver==='object'||typeof receiver==='function')){
          if(owner==='AlgorithmParameters'?parameterObjectHas(receiver):factoryOwnerGet(receiver)===owner)return;
          receiver=javaPrototype(receiver);
        }
        javaAccessError();
      }
      function classArgumentMethod(object,owner,method,arity){
        var fn=classMethodCache[owner];
        if(!fn){fn=function(){'use strict';
          if(new.target)javaAccessError();
          readerClassArgument(arguments[arity-1],owner+'.'+method,arguments.length,arity,arguments[0],this,owner);
        };javaDefine(fn,'name',{value:method,writable:false,enumerable:false,configurable:true});classMethodCache[owner]=fn;}
        javaDefine(object,method,{get:function(){return fn;},set:javaAccessError,enumerable:true,configurable:false});
      }
      function javaImportError(name){var error=new JavaError('Java 类导入歧义：'+name);javaDefine(error,'name',{value:'InternalError',writable:true,configurable:true});throw error;}
      \#(ScriptStringCase.javascript)
      \#(ScriptStringWhitespace.javascript)
      \#(ScriptStringArrays.javascript)
      \#(ScriptAndroidRegex.javascript)
      function unsupported(name){__unsupported('Java 类／对象 '+name);}
      function call(method,args,codec){var value=JSON.parse((codec?__javaType:__javaCrypto)(method,JSON.stringify(args)));if(value&&value.__javaException)throw new Error(value.__javaException);return value;}
      function integer(value){if(typeof value!=='number'||!Number.isInteger(value)||value<-2147483648||value>2147483647)throw new Error('Java int 参数无效');return value;}
      function bytes(value){if(!Array.isArray(value))throw new Error('Java byte[] 参数无效');if(value.length>1048576)unsupported('byte[] 超过 1 MiB');return value;}
      function slice(value,offset,length){value=bytes(value);offset=integer(offset);length=integer(length);if(offset<0||length<0||offset>value.length-length)throw new Error('Java 字节范围无效');return __bytes(value.slice(offset,offset+length));}
      function utf8(value){return __bytes(JSON.parse(__utility('strToBytes',NativeString(value),'utf-8')));}
      function charset(value){return charsets.get(value)||NativeString(value);}
      function text(value,encoding){return JSON.parse(__utility('bytesToStr',JSON.stringify(bytes(value)),encoding===undefined?'utf-8':stringEncoding(encoding)));}
      function charsetObject(name){if(charsetObjects[name])return charsetObjects[name];var object={
        name:function(){return name;},displayName:function(){if(arguments.length)unsupported('Charset.displayName Locale');return name;},toString:function(){return name;},
        isRegistered:function(){return true;},canEncode:function(){return true;},equals:function(other){return charsets.get(other)===name;},
        compareTo:function(other){var rhs=charsets.get(other);if(!rhs)throw new Error('Charset.compareTo 类型无效');var a=name.toLowerCase(),b=rhs.toLowerCase();for(var i=0;i<Math.min(a.length,b.length);i++)if(a.charCodeAt(i)!==b.charCodeAt(i))return a.charCodeAt(i)-b.charCodeAt(i);return a.length-b.length;},
        hashCode:function(){var h=0;for(var i=0;i<name.length;i++)h=(h*31+name.charCodeAt(i))|0;return h;},
        contains:function(other){var rhs=charsets.get(other);if(!rhs)throw new Error('Charset.contains 类型无效');return name===rhs||name.indexOf('UTF-')===0||rhs==='US-ASCII';},
        aliases:function(){unsupported('Charset.aliases Set');},newEncoder:function(){unsupported('Charset.newEncoder');},newDecoder:function(){unsupported('Charset.newDecoder');}};
        Object.defineProperty(object,'__charset',{value:name});charsets.set(object,name);charsetObjects[name]=object;return javaObject(object,'Charset');
      }
      var standardCharsetAliases={
        'US-ASCII':['ASCII','ANSI_X3.4-1968','cp367','csASCII','iso-ir-6','iso_646.irv:1983','ANSI_X3.4-1986','ascii7','default','ISO_646.irv:1991','ISO646-US','IBM367','646','us'],
        'ISO-8859-1':['819','ISO8859-1','l1','ISO_8859-1:1987','ISO_8859-1','8859_1','iso-ir-100','latin1','cp819','ISO8859_1','IBM819','ISO_8859_1','IBM-819','csISOLatin1'],
        'UTF-8':['UTF8','unicode-1-1-utf-8'],
        'UTF-16':['UTF_16','utf16','unicode','UnicodeBig'],
        'UTF-16BE':['X-UTF-16BE','UTF_16BE','ISO-10646-UCS-2','UnicodeBigUnmarked'],
        'UTF-16LE':['UnicodeLittleUnmarked','UTF_16LE','X-UTF-16LE']};
      Object.keys(standardCharsetAliases).forEach(function(name){[name].concat(standardCharsetAliases[name]).forEach(function(alias){charsetNames[alias.toLowerCase()]=name;});});
      function charsetName(value){if(value===null)throw new Error('Charset 名称不能为 null');value=NativeString(value);if(!/^[a-zA-Z0-9][a-zA-Z0-9+._:-]*$/.test(value))throw new Error('Charset 名称语法无效');var name=charsetNames[value.toLowerCase()];if(!name)unsupported('Charset '+value);return name;}
      var Charset={forName:function(value){return charsetObject(charsetName(value));},isSupported:function(value){charsetName(value);return true;},defaultCharset:function(){return charsetObject('UTF-8');},availableCharsets:function(){unsupported('Charset.availableCharsets');}};
      var StandardCharsets={};Object.keys(standardCharsetAliases).forEach(function(name){StandardCharsets[name.replace(/-/g,'_')]=charsetObject(name);});
      function stringText(value){if(value===null)throw new Error('Java String 参数不能为 null');return NativeString(value);}
      function stringCost(length){stringWork+=length;if(length>4194304||stringWork>67108864)unsupported('String 运算超过 UTF-16 输入或累计预算');}
      function stringResult(value){if(value===''){if(!emptyString)emptyString=JavaString('');return emptyString;}return JavaString(value);}
      function stringChar(value){
        if(typeof value==='string'||strings.has(value)){value=NativeString(value);if(value.length!==1)throw new Error('无法转换为 Java char');return value.charCodeAt(0);}
        var n=rhinoInt(value);if(n<0||n>65535)throw new Error('Java char 越界');return n;
      }
      function stringNeedle(value){
        if(typeof value==='number'){var n=rhinoInt(value);return n<0||n>1114111?null:String.fromCodePoint(n);}
        return stringText(value);
      }
      function highSurrogate(n){return n>=55296&&n<=56319;}
      function lowSurrogate(n){return n>=56320&&n<=57343;}
      function JavaString(value,a,b,c){
        var result='';
        if(value===null)throw new Error('Java String(null) 构造函数不明确');
        if(arguments.length===0)result='';
        else if(characterArrays.has(value)){
          if(arguments.length!==1&&arguments.length!==3)throw new Error('String char[] 构造函数参数无效');
          var chars=characterArrays.get(value);result=arrayText(chars,arguments.length===1?0:a,arguments.length===1?chars.length:b);
        }else if(stringArrays.has(value)){
          if(arguments.length!==1)throw new Error('String[] 没有匹配的 String 构造函数');result=NativeString(value);
        }else if(Array.isArray(value)){
          if(!value.__byteArray&&arguments.length!==4)throw new Error('Java String 的 byte[]／char[] 重载不明确');
          var data=copyArray(value,false);
          if(arguments.length===2&&(typeof a==='number'||integers.has(a)))result=arrayText(data,0,data.length,rhinoInt(a));
          else if(arguments.length===4&&(typeof c==='number'||integers.has(c)))result=arrayText(data,b,c,rhinoInt(a));
          else if(arguments.length===1)result=text(data);
          else if(arguments.length===2){if(a===null||a===undefined)throw new Error('String 字符集不能为空');result=text(data,a);}
          else if(arguments.length===3)result=text(slice(data,rhinoInt(a),rhinoInt(b)));
          else if(arguments.length===4){if(c===null||c===undefined)throw new Error('String 字符集不能为空');result=text(slice(data,rhinoInt(a),rhinoInt(b)),c);}
          else throw new Error('String byte[] 构造函数参数无效');
        }else{
          if(arguments.length!==1)unsupported('String 构造函数重载');
          result=strings.has(value)?strings.get(value):NativeString(value);
        }
        stringUnits+=result.length;if(result.length>4194304||stringUnits>16777216||++stringObjects>4096)unsupported('String 对象或累计 UTF-16 字符超过限制');
        function range(start,end){start=rhinoInt(start);end=rhinoInt(end);if(start<0||end<start||end>result.length)throw new Error('String 索引越界');return start===0&&end===result.length?object:stringResult(result.substring(start,end));}
        function find(value,from,backwards){var needle=stringNeedle(value);if(needle===null)return -1;stringCost(result.length+needle.length);if(backwards&&from<0)return -1;return backwards?result.lastIndexOf(needle,from):result.indexOf(needle,from);}
        function point(index){var a=result.charCodeAt(index),b=result.charCodeAt(index+1);return highSurrogate(a)&&lowSurrogate(b)?65536+((a-55296)<<10)+b-56320:a;}
        function strip(leading,trailing){
          stringCost(result.length);var start=0,end=result.length;
          if(leading)while(start<end&&stringWhitespace(result.charCodeAt(start)))start++;
          if(trailing)while(end>start&&stringWhitespace(result.charCodeAt(end-1)))end--;
          return start===end?stringResult(''):range(start,end);
        }
        function compareCase(other){other=stringText(other);stringCost(result.length+other.length);for(var i=0;i<Math.min(result.length,other.length);i++){var difference=caseFold(result.charCodeAt(i))-caseFold(other.charCodeAt(i));if(difference)return difference;}return result.length-other.length;}
        function region(ignore,start,other,offset,length){
          start=rhinoInt(start);other=other===null?null:NativeString(other);offset=rhinoInt(offset);length=rhinoInt(length);
          if(start<0||offset<0||start>result.length-length)return false;if(other===null)throw new Error('String.regionMatches 的 String 参数不能为 null');if(offset>other.length-length)return false;
          stringCost(Math.max(0,length));for(var i=0;i<length;i++){var a=result.charCodeAt(start+i),b=other.charCodeAt(offset+i);if(a!==b&&(!ignore||caseFold(a)!==caseFold(b)))return false;}return true;
        }
        var object={toString:function(){if(arguments.length)throw new Error('String.toString 无参数');return object;},valueOf:function(){if(arguments.length)unsupported('String.valueOf 对象重载');throw new Error('String.valueOf 没有匹配的对象方法');},toJSON:function(){return result;},
          length:function(){if(arguments.length)throw new Error('String.length 无参数');return result.length;},isEmpty:function(){if(arguments.length)throw new Error('String.isEmpty 无参数');return result.length===0;},
          charAt:function(index){if(arguments.length!==1)throw new Error('String.charAt 需要索引');index=rhinoInt(index);if(index<0||index>=result.length)throw new Error('String 索引越界');return result.charCodeAt(index);},
          codePointAt:function(index){if(arguments.length!==1)throw new Error('String.codePointAt 需要索引');index=rhinoInt(index);if(index<0||index>=result.length)throw new Error('String 索引越界');return point(index);},
          codePointBefore:function(index){if(arguments.length!==1)throw new Error('String.codePointBefore 需要索引');index=rhinoInt(index);if(index<1||index>result.length)throw new Error('String 索引越界');var a=result.charCodeAt(index-1),b=result.charCodeAt(index-2);return lowSurrogate(a)&&highSurrogate(b)?65536+((b-55296)<<10)+a-56320:a;},
          codePointCount:function(start,end){if(arguments.length!==2)throw new Error('String.codePointCount 需要两个索引');start=rhinoInt(start);end=rhinoInt(end);if(start<0||end<start||end>result.length)throw new Error('String 索引越界');stringCost(end-start);var count=0;while(start<end){if(highSurrogate(result.charCodeAt(start))&&start+1<end&&lowSurrogate(result.charCodeAt(start+1)))start++;start++;count++;}return count;},
          offsetByCodePoints:function(index,offset){
            if(arguments.length!==2)throw new Error('String.offsetByCodePoints 需要索引和偏移');index=rhinoInt(index);offset=rhinoInt(offset);if(index<0||index>result.length)throw new Error('String 索引越界');stringCost(Math.min(result.length,Math.abs(offset)*2));
            while(offset>0){if(index>=result.length)throw new Error('String 字符偏移越界');if(highSurrogate(result.charCodeAt(index))&&lowSurrogate(result.charCodeAt(index+1)))index++;index++;offset--;}
            while(offset<0){if(index<=0)throw new Error('String 字符偏移越界');index--;if(lowSurrogate(result.charCodeAt(index))&&highSurrogate(result.charCodeAt(index-1)))index--;offset++;}return index;
          },
          getBytes:function(encoding){if(arguments.length===4)return stringCopy(result,arguments[0],arguments[1],arguments[2],arguments[3],false);if(arguments.length>1)throw new Error('String.getBytes 参数无效');return arguments.length?stringBytes(result,encoding):stringBytes(result);},
          getChars:function(start,end,destination,offset){if(arguments.length!==4)throw new Error('String.getChars 需要四个参数');return stringCopy(result,start,end,destination,offset,true);},
          toCharArray:function(){if(arguments.length)throw new Error('String.toCharArray 无参数');return characterArray(result);},
          split:function(regex,limit){if(arguments.length<1||arguments.length>2)throw new Error('String.split 参数无效');return stringFastSplit(result,regex,arguments.length===2?limit:0,range);},
          matches:function(regex){regexArity(arguments.length,1,1);return stringRegex(object,regex);},
          replaceAll:function(regex,replacement){regexArity(arguments.length,2,2);return stringRegex(object,regex,replacement,false);},
          replaceFirst:function(regex,replacement){regexArity(arguments.length,2,2);return stringRegex(object,regex,replacement,true);},
          equals:function(other){return (typeof other==='string'||strings.has(other))&&NativeString(other)===result;},
          equalsIgnoreCase:function(other){if(arguments.length!==1)throw new Error('String.equalsIgnoreCase 需要一个 String 参数');if(other===null)return false;other=NativeString(other);return result.length===other.length&&region(true,0,other,0,result.length);},
          compareToIgnoreCase:function(other){if(arguments.length!==1)throw new Error('String.compareToIgnoreCase 需要一个 String 参数');return compareCase(other);},
          regionMatches:function(ignore,start,other,offset,length){if(arguments.length===4)return region(false,ignore,start,other,offset);if(arguments.length!==5||typeof ignore!=='boolean')throw new Error('String.regionMatches 没有匹配的参数');return region(ignore,start,other,offset,length);},
          compareTo:function(other){if(arguments.length!==1||(typeof other!=='string'&&typeof other!=='number'&&!strings.has(other)))throw new Error('String.compareTo 没有匹配的 String 参数');other=stringText(other);stringCost(result.length+other.length);for(var i=0;i<Math.min(result.length,other.length);i++){var difference=result.charCodeAt(i)-other.charCodeAt(i);if(difference)return difference;}return result.length-other.length;},
          contains:function(other){if(arguments.length!==1||(typeof other!=='string'&&!strings.has(other)))throw new Error('String.contains 需要字符序列');other=stringText(other);stringCost(result.length+other.length);return result.indexOf(other)>=0;},
          startsWith:function(other,offset){if(arguments.length<1||arguments.length>2)throw new Error('String.startsWith 参数无效');other=stringText(other);offset=arguments.length===2?rhinoInt(offset):0;stringCost(other.length);return offset>=0&&offset<=result.length-other.length&&result.indexOf(other,offset)===offset;},
          endsWith:function(other){if(arguments.length!==1)throw new Error('String.endsWith 需要字符串');other=stringText(other);stringCost(other.length);var offset=result.length-other.length;return offset>=0&&result.indexOf(other,offset)===offset;},
          substring:function(start,end){if(arguments.length<1||arguments.length>2)throw new Error('String.substring 参数无效');return range(start,arguments.length===2?end:result.length);},
          subSequence:function(start,end){if(arguments.length!==2)throw new Error('String.subSequence 需要两个索引');return range(start,end);},
          concat:function(other){if(arguments.length!==1)throw new Error('String.concat 需要字符串');other=stringText(other);if(!other.length)return object;stringCost(result.length+other.length);return JavaString(result+other);},
          indexOf:function(value,from){if(arguments.length<1||arguments.length>2)throw new Error('String.indexOf 参数无效');return find(value,arguments.length===2?rhinoInt(from):0,false);},
          lastIndexOf:function(value,from){if(arguments.length<1||arguments.length>2)throw new Error('String.lastIndexOf 参数无效');return find(value,arguments.length===2?rhinoInt(from):result.length,true);},
          trim:function(){if(arguments.length)throw new Error('String.trim 无参数');stringCost(result.length);var start=0,end=result.length;while(start<end&&result.charCodeAt(start)<=32)start++;while(end>start&&result.charCodeAt(end-1)<=32)end--;return range(start,end);},
          strip:function(){if(arguments.length)throw new Error('String.strip 无参数');return strip(true,true);},
          stripLeading:function(){if(arguments.length)throw new Error('String.stripLeading 无参数');return strip(true,false);},
          stripTrailing:function(){if(arguments.length)throw new Error('String.stripTrailing 无参数');return strip(false,true);},
          isBlank:function(){if(arguments.length)throw new Error('String.isBlank 无参数');stringCost(result.length);for(var i=0;i<result.length;i++)if(!stringWhitespace(result.charCodeAt(i)))return false;return true;},
          repeat:function(count){if(arguments.length!==1)throw new Error('String.repeat 需要一个 int 参数');count=rhinoInt(count);if(count<0)throw new Error('String.repeat 次数不能为负数');if(count===1)return object;if(!count||!result.length)return stringResult('');var length=result.length*count;stringCost(length);if(stringUnits+length>16777216||stringObjects>=4096)unsupported('String 重复结果超过累计对象或文本预算');return JavaString(result.repeat(count));},
          hashCode:function(){if(arguments.length)throw new Error('String.hashCode 无参数');stringCost(result.length);var hash=0;for(var i=0;i<result.length;i++)hash=(hash*31+result.charCodeAt(i))|0;return hash;},
          replace:function(before,after){
            if(arguments.length!==2)throw new Error('String.replace 需要两个参数');
            var chars=typeof before==='number'||typeof after==='number'||integers.has(before)||integers.has(after);
            if(chars){before=String.fromCharCode(stringChar(before));after=String.fromCharCode(stringChar(after));if(before===after)return object;}
            else {if((typeof before!=='string'&&!strings.has(before))||(typeof after!=='string'&&!strings.has(after)))throw new Error('String.replace 需要字符序列');before=stringText(before);after=stringText(after);}
            stringCost(result.length+before.length+after.length);
            var at=result.indexOf(before);if(at<0)return object;
            var count=0,cursor=0;
            if(!before.length)count=result.length+1;
            else {while(at>=0){count++;cursor=at+before.length;at=result.indexOf(before,cursor);}}
            var length=result.length+count*(after.length-before.length);stringCost(length);
            if(before.length)return JavaString(result.split(before).join(after));
            return JavaString(result.length?after+result.split('').join(after)+after:after);
          },
          getClass:javaGetClass('String')};
        javaDefine(object,'getClass',{get:function(){return javaGetClass('String');},set:javaAccessError});
        Object.defineProperty(object,Symbol.toPrimitive,{value:function(){return result;}});
        object=new NativeProxy(object,{get:function(target,key){if(key in target)return target[key];if(typeof key==='symbol'||key==='__html'||key==='then')return undefined;unsupported('String.'+NativeString(key));},set:function(target,key,value,receiver){if(key==='toString'||key===readerJavaStringPrimitive)javaAccessError();return readerJavaStringSet(target,key,value,receiver);}});
        strings.set(object,result);javaObjectAdd(object);return object;
      }
      JavaString.copyValueOf=function(value,offset,count){if(arguments.length!==1&&arguments.length!==3)throw new Error('String.copyValueOf 参数无效');var data=copyArray(value,true);return JavaString(arrayText(data,arguments.length===1?0:offset,arguments.length===1?data.length:count));};
      JavaString.valueOf=function(value,offset,count){if(arguments.length===3||(arguments.length===1&&(characterArrays.has(value)||(Array.isArray(value)&&!value.__byteArray))))return JavaString.copyValueOf.apply(null,arguments);if(arguments.length!==1||value===null)throw new Error('String.valueOf 重载不明确');return strings.has(value)?value:JavaString(NativeString(value));};
      JavaString=new NativeProxy(JavaString,{get:function(target,key){if(key in target)return target[key];if(typeof key==='symbol'||key==='then'||key==='toJSON'||key==='__javaPackage'||key==='__html')return undefined;unsupported('String 静态方法／字段 '+NativeString(key));},set:function(){unsupported('String 静态方法／字段修改');}});
      function rhinoInt(value){
        if(value===null||value===undefined||typeof value==='boolean')throw new Error('无法转换为 Java int');
        var number=Math.trunc(Number(value));if(!Number.isFinite(number)||number<-2147483648||number>2147483647)throw new Error('Java int 越界');return number===0?0:number;
      }
      var decimalStarts=[48,1632,1776,1984,2406,2534,2662,2790,2918,3046,3174,3302,3430,3558,3664,3792,3872,4160,4240,6112,6160,6470,6608,6784,6800,6992,7088,7232,7248,42528,43216,43264,43472,43504,43600,44016,65296];
      function javaDigit(char){
        if(char>=65&&char<=90)return char-55;if(char>=97&&char<=122)return char-87;
        if(char>=65313&&char<=65338)return char-65303;if(char>=65345&&char<=65370)return char-65335;
        for(var i=0;i<decimalStarts.length;i++)if(char>=decimalStarts[i]&&char<decimalStarts[i]+10)return char-decimalStarts[i];return -1;
      }
      function parseInteger(value,radix){
        if(value===null)throw new Error('Integer 文字不能为 null');value=NativeString(value);radix=radix===undefined?10:rhinoInt(radix);
        if(value.length>65536)unsupported('Integer 文字超过 65536 个 UTF-16 字符');
        if(radix<2||radix>36||value.length===0)throw new Error('Integer 文字或进制无效');
        var i=0,negative=value.charAt(0)==='-',signed=negative||value.charAt(0)==='+',limit=negative?2147483648:2147483647,n=0;
        if(signed)i++;if(i===value.length)throw new Error('Integer 缺少数字');
        for(;i<value.length;i++){var digit=javaDigit(value.charCodeAt(i));if(digit<0||digit>=radix||n>Math.floor((limit-digit)/radix))throw new Error('Integer 文字无效或溢出');n=n*radix+digit;}
        return n===0?0:negative?-n:n;
      }
      function boxedInteger(value){
        if(++integerObjects>4096)unsupported('Integer 对象超过 4096 个');
        var object={intValue:function(){if(arguments.length)throw new Error('intValue 无参数');return value;},
          byteValue:function(){if(arguments.length)throw new Error('byteValue 无参数');return (value<<24)>>24;},
          shortValue:function(){if(arguments.length)throw new Error('shortValue 无参数');return (value<<16)>>16;},
          longValue:function(){if(arguments.length)throw new Error('longValue 无参数');return value;},
          floatValue:function(){if(arguments.length)throw new Error('floatValue 无参数');return Math.fround(value);},
          doubleValue:function(){if(arguments.length)throw new Error('doubleValue 无参数');return value;},
          hashCode:function(){if(arguments.length)throw new Error('hashCode 无参数');return value;},
          equals:function(other){if(arguments.length!==1)throw new Error('equals 需要对象');return integers.has(other)&&integers.get(other)===value;},
          compareTo:function(other){if(arguments.length!==1||(!integers.has(other)&&typeof other!=='number'))throw new Error('compareTo 需要 Integer');var rhs=integers.has(other)?integers.get(other):rhinoInt(other);return value<rhs?-1:value>rhs?1:0;},
          toString:function(){if(arguments.length)throw new Error('Integer.toString 对象重载尚未匹配');return JavaString(NativeString(value));},
          valueOf:function(){return JavaInteger.valueOf.apply(null,arguments);},toJSON:function(){return value;}};
        Object.defineProperty(object,Symbol.toPrimitive,{value:function(hint){return hint==='string'?NativeString(value):value;}});
        object=new NativeProxy(object,{get:function(target,key){if(key in target)return target[key];if(typeof key==='symbol'||key==='__html'||key==='then')return undefined;unsupported('Integer.'+NativeString(key));}});
        integers.set(object,value);return javaObject(object,'Integer');
      }
      function JavaInteger(value){
        if(arguments.length!==1)throw new Error('Integer 构造函数需要一个参数');
        return boxedInteger(typeof value==='string'||strings.has(value)||Array.isArray(value)?parseInteger(value):rhinoInt(value));
      }
      JavaInteger.MIN_VALUE=-2147483648;JavaInteger.MAX_VALUE=2147483647;JavaInteger.SIZE=32;JavaInteger.BYTES=4;
      JavaInteger.TYPE=null;
      JavaInteger.valueOf=function(value,radix){
        if(arguments.length<1||arguments.length>2)throw new Error('Integer.valueOf 参数无效');
        var n=arguments.length===2||typeof value==='string'||strings.has(value)||Array.isArray(value)?parseInteger(value,arguments.length===2?rhinoInt(radix):undefined):rhinoInt(value);
        if(n>=-128&&n<=127){if(!integerCache[n])integerCache[n]=boxedInteger(n);return integerCache[n];}return boxedInteger(n);
      };
      JavaInteger.parseInt=function(value,radix){if(arguments.length<1||arguments.length>2)unsupported('Integer.parseInt CharSequence 重载');return parseInteger(value,arguments.length===2?rhinoInt(radix):undefined);};
      JavaInteger.toString=function(value,radix){if(arguments.length<1||arguments.length>2)throw new Error('Integer.toString 参数无效');value=rhinoInt(value);radix=arguments.length===2?rhinoInt(radix):10;return JavaString(value.toString(radix<2||radix>36?10:radix));};
      JavaInteger.decode=function(value){
        if(arguments.length!==1||value===null)throw new Error('Integer.decode 参数无效');value=NativeString(value);
        var sign='',index=0,radix=10;if(value.charAt(0)==='-'||value.charAt(0)==='+'){sign=value.charAt(0);index++;}
        if(value.slice(index,index+2).toLowerCase()==='0x'){index+=2;radix=16;}
        else if(value.charAt(index)==='#'){index++;radix=16;}
        else if(value.charAt(index)==='0'&&value.length>index+1){index++;radix=8;}
        if(value.charAt(index)==='-'||value.charAt(index)==='+')throw new Error('Integer.decode 符号位置无效');
        return JavaInteger.valueOf(parseInteger(sign+value.slice(index),radix));
      };
      function unary(fn){return function(n){if(arguments.length!==1)throw new Error('Integer 方法需要一个 int');return fn(rhinoInt(n));};}
      function binary(fn){return function(a,b){if(arguments.length!==2)throw new Error('Integer 方法需要两个 int');return fn(rhinoInt(a),rhinoInt(b));};}
      JavaInteger.compare=binary(function(a,b){return a<b?-1:a>b?1:0;});JavaInteger.sum=binary(function(a,b){return (a+b)|0;});JavaInteger.max=binary(Math.max);JavaInteger.min=binary(Math.min);
      JavaInteger.hashCode=unary(function(n){return n;});JavaInteger.signum=unary(function(n){return n<0?-1:n>0?1:0;});
      JavaInteger.bitCount=unary(function(n){var c=0;while(n){n&=n-1;c++;}return c;});JavaInteger.numberOfLeadingZeros=unary(Math.clz32);
      JavaInteger.numberOfTrailingZeros=unary(function(n){return n===0?32:31-Math.clz32(n&-n);});
      JavaInteger.highestOneBit=unary(function(n){return n===0?0:1<<(31-Math.clz32(n));});JavaInteger.lowestOneBit=unary(function(n){return n&-n;});
      JavaInteger.reverse=unary(function(n){var r=0;for(var i=0;i<32;i++){r=(r<<1)|(n&1);n>>>=1;}return r;});
      JavaInteger.reverseBytes=unary(function(n){return (n>>>24)|((n>>>8)&0xff00)|((n<<8)&0xff0000)|(n<<24);});
      JavaInteger.rotateLeft=binary(function(n,b){return (n<<b)|(n>>>-b);});JavaInteger.rotateRight=binary(function(n,b){return (n>>>b)|(n<<-b);});
      JavaInteger.toHexString=unary(function(n){return JavaString((n>>>0).toString(16));});JavaInteger.toOctalString=unary(function(n){return JavaString((n>>>0).toString(8));});JavaInteger.toBinaryString=unary(function(n){return JavaString((n>>>0).toString(2));});
      JavaInteger=new NativeProxy(JavaInteger,{get:function(target,key){if(key in target)return target[key];if(typeof key==='symbol'||key==='then'||key==='toJSON'||key==='__javaPackage')return undefined;unsupported('Integer.'+NativeString(key));},set:function(target,key,value){if(key==='TYPE')javaAccessError();if(['MIN_VALUE','MAX_VALUE','SIZE','BYTES'].indexOf(key)>=0)throw new Error('Integer 静态常量不能修改');unsupported('Integer 静态字段 '+NativeString(key));}});
      globalThis.__javaIntegerValue=function(value){return integers.get(value);};globalThis.__javaWrapInteger=function(value){return JavaInteger.valueOf(value);};
      globalThis.__javaInt=rhinoInt;
      function SecretKeySpec(value,a,b,c){
        var data,algorithm;
        if(arguments.length===2){data=bytes(value).slice();algorithm=a;}
        else if(arguments.length===4){data=slice(value,a,b);algorithm=c;}
        else unsupported('SecretKeySpec 构造函数重载');
        if(data.length===0||algorithm===null)throw new Error('SecretKeySpec 参数无效');
        algorithm=NativeString(algorithm);
        var key={getEncoded:function(){return __bytes(data.slice());},getAlgorithm:function(){return algorithm;},getFormat:function(){return 'RAW';}};
        keys.set(key,{data:data,algorithm:algorithm});return javaObject(key,'SecretKeySpec');
      }
      function IvParameterSpec(value,offset,length){
        var data=arguments.length===1?bytes(value).slice():slice(value,offset,length);
        var object={getIV:function(){return __bytes(data.slice());}};params.set(object,{kind:'IV',iv:data,tag:null});return javaObject(object,'IvParameterSpec');
      }
      function desSpec(algorithm,size){
        var constructor=function(value,offset){if(arguments.length>2)unsupported(algorithm+'KeySpec 重载');value=bytes(value);offset=offset===undefined?0:integer(offset);var data=slice(value,offset,size).slice(),object={getKey:function(){return __bytes(data.slice());}};keySpecs.set(object,{data:data,algorithm:algorithm});return javaObject(object,algorithm+'KeySpec');};
        constructor[algorithm==='DES'?'DES_KEY_LEN':'DES_EDE_KEY_LEN']=size;
        constructor.isParityAdjusted=function(value,offset){value=slice(value,integer(offset),size);return value.every(function(b){b&=255;var n=0;for(var i=0;i<8;i++)n+=b>>i&1;return n%2===1;});};
        if(algorithm==='DES')constructor.isWeak=function(value,offset){var hex=slice(value,integer(offset),8).map(function(b){return ('0'+(b&255).toString(16)).slice(-2);}).join('');return ['0101010101010101','fefefefefefefefe','e0e0e0e0f1f1f1f1','1f1f1f1f0e0e0e0e','011f011f010e010e','1f011f010e010e01','01e001e001f101f1','e001e001f101f101','01fe01fe01fe01fe','fe01fe01fe01fe01','1fe01fe00ef10ef1','e01fe01ff10ef10e','1ffe1ffe0efe0efe','fe1ffe1ffe0efe0e','e0fee0fef1fef1fe','fee0fee0fef1fef1'].indexOf(hex)>=0;};return constructor;
      }
      var DESKeySpec=desSpec('DES',8),DESedeKeySpec=desSpec('DESede',24);
      var SecretKeyFactory={getInstance:function(algorithm){if(arguments.length!==1)unsupported('SecretKeyFactory Provider 重载');algorithm=NativeString(algorithm);if(!/^DES(?:ede)?$/i.test(algorithm))unsupported('SecretKeyFactory '+algorithm);
        function generate(spec){var value=keySpecs.get(spec);if(!value||value.algorithm.toUpperCase()!==algorithm.toUpperCase())throw new Error('SecretKeyFactory KeySpec 不匹配');return SecretKeySpec(__bytes(call('secretKey',[value.data,algorithm],true)),algorithm);}
        var object={getAlgorithm:function(){return algorithm;},generateSecret:generate,getProvider:function(){unsupported('SecretKeyFactory.getProvider');},
          translateKey:function(key){var value=keys.get(key);if(!value||value.algorithm.toUpperCase()!==algorithm.toUpperCase())throw new Error('SecretKeyFactory Key 不匹配');return generate((algorithm.toUpperCase()==='DES'?DESKeySpec:DESedeKeySpec)(__bytes(value.data)));}};
        factoryOwnerSet(object,'SecretKeyFactory');classArgumentMethod(object,'SecretKeyFactory','getKeySpec',2);return javaObject(object,'SecretKeyFactory');
      }};
      function digestObject(algorithm,keyed,id){
        function incoming(args){if(args.length===1){if(typeof args[0]==='number'){var n=integer(args[0]);if(n<-128||n>127)throw new Error('Java byte 参数越界');return __bytes([n]);}return bytes(args[0]);}if(args.length===3)return slice(args[0],args[1],args[2]);unsupported('MessageDigest／Mac.update ByteBuffer 重载');}
        function output(target,offset,length){target=bytes(target);offset=integer(offset);length=integer(length);var size=call('digest.getLength',[id]);if(offset<0||length<size||offset>target.length-length)throw new Error('摘要／Mac 输出缓冲区不足');var v=call('digest.doFinal',[id,__bytes([])]);for(var i=0;i<v.length;i++)target[offset+i]=v[i];return v.length;}
        var object={getAlgorithm:function(){return algorithm;},update:function(){call('digest.update',[id,incoming(arguments)]);},reset:function(){call('digest.reset',[id]);},getProvider:function(){unsupported('MessageDigest／Mac.getProvider');},
          clone:function(){return digestObject(algorithm,keyed,call('digest.clone',[id]));}};
        if(keyed){object.getMacLength=function(){return call('digest.getLength',[id]);};object.init=function(key,parameter){if(arguments.length>2||parameter!=null)unsupported('Mac.init AlgorithmParameterSpec');var material=keys.get(key);call('digest.init',[id,material?material.data:__bytes([])]);};
          object.doFinal=function(value,offset){if(arguments.length===2){output(value,offset,value.length-offset);return;}if(arguments.length>1)unsupported('Mac.doFinal 重载');return __bytes(call('digest.doFinal',[id,arguments.length?bytes(value):__bytes([])]));};
        }else{object.getDigestLength=function(){return call('digest.getLength',[id]);};object.digest=function(value,offset,length){if(arguments.length===3)return output(value,offset,length);if(arguments.length>1)unsupported('MessageDigest.digest 重载');return __bytes(call('digest.doFinal',[id,arguments.length?bytes(value):__bytes([])]));};}
        return javaObject(object,keyed?'Mac':'MessageDigest');
      }
      var MessageDigest={getInstance:function(algorithm){if(arguments.length!==1)unsupported('MessageDigest.getInstance Provider 重载');algorithm=NativeString(algorithm);return digestObject(algorithm,false,call('createDigest',[algorithm,false]));},
        isEqual:function(a,b){if(a===b)return true;if(a===null||b===null)return false;a=bytes(a);b=bytes(b);var different=a.length^b.length;for(var i=0;i<a.length;i++)different|=(a[i]&255)^((b[i%b.length]||0)&255);return different===0;}};
      var Mac={getInstance:function(algorithm){if(arguments.length!==1)unsupported('Mac.getInstance Provider 重载');algorithm=NativeString(algorithm);return digestObject(algorithm,true,call('createDigest',[algorithm,true]));}};
      function encodedSpec(format,privateKey){return function(value){if(arguments.length!==1)unsupported('EncodedKeySpec 构造重载');var data=bytes(value).slice(),object={getEncoded:function(){return __bytes(data.slice());},getFormat:function(){return format;}};encodedSpecs.set(object,{data:data,privateKey:privateKey});return javaObject(object,privateKey?'PKCS8EncodedKeySpec':'X509EncodedKeySpec');};}
      var PKCS8EncodedKeySpec=encodedSpec('PKCS#8',true),X509EncodedKeySpec=encodedSpec('X.509',false);
      function keyObject(data,name,privateKey){data=bytes(data).slice();var object={getEncoded:function(){return __bytes(data.slice());},getAlgorithm:function(){return name;},getFormat:function(){return privateKey?'PKCS#8':'X.509';}};keys.set(object,{data:data,algorithm:name,privateKey:privateKey});return javaObject(object,name+(privateKey?'PrivateKey':'PublicKey'));}
      var KeyFactory={getInstance:function(algorithm){if(arguments.length!==1)unsupported('KeyFactory.getInstance Provider 重载');algorithm=NativeString(algorithm);var name=algorithm.toUpperCase();if(name!=='RSA'&&name!=='EC')unsupported('KeyFactory '+algorithm);
        function generate(spec,privateKey){var value=encodedSpecs.get(spec);if(!value||value.privateKey!==privateKey)throw new Error('KeyFactory KeySpec 不匹配');return keyObject(call('javaKey',[name,value.data,privateKey]),name,privateKey);}
        var object={getAlgorithm:function(){return algorithm;},generatePrivate:function(spec){return generate(spec,true);},generatePublic:function(spec){return generate(spec,false);},getProvider:function(){unsupported('KeyFactory.getProvider');},
          translateKey:function(key){var value=keys.get(key);if(!value||value.algorithm!==name||typeof value.privateKey!=='boolean')throw new Error('KeyFactory Key 不匹配');return generate((value.privateKey?PKCS8EncodedKeySpec:X509EncodedKeySpec)(__bytes(value.data)),value.privateKey);}};
        factoryOwnerSet(object,'KeyFactory');classArgumentMethod(object,'KeyFactory','getKeySpec',2);return javaObject(object,'KeyFactory');
      }};
      function signatureObject(algorithm,id){
        if(signatureObjects.has(id))return signatureObjects.get(id);
        function init(key,signing){var material=keys.get(key);if(!material||material.privateKey!==signing)throw new Error('Signature 密钥类型不匹配');call('signature.init',[id,material.data,material.algorithm,signing]);}
        var object={getAlgorithm:function(){return algorithm;},initSign:function(key){if(arguments.length!==1)unsupported('Signature.initSign SecureRandom');init(key,true);},initVerify:function(key){if(arguments.length!==1)unsupported('Signature.initVerify Certificate');init(key,false);},
          update:function(value,offset,length){var data;if(arguments.length===1&&typeof value==='number'){value=integer(value);if(value<-128||value>127)throw new Error('Java byte 参数越界');data=__bytes([value]);}else if(arguments.length===1)data=bytes(value);else if(arguments.length===3)data=slice(value,offset,length);else unsupported('Signature.update ByteBuffer');call('signature.update',[id,data]);},
          sign:function(target,offset,length){if(arguments.length===0)return __bytes(call('signature.sign',[id]));if(arguments.length!==3)unsupported('Signature.sign 重载');target=bytes(target);offset=integer(offset);length=integer(length);if(offset<0||length<0||offset>target.length-length)throw new Error('Signature 输出缓冲区范围无效');var result=call('signature.sign',[id]);if(result.length>length)throw new Error('Signature 输出缓冲区不足');for(var i=0;i<result.length;i++)target[offset+i]=result[i];return result.length;},
          verify:function(value,offset,length){var data=arguments.length===1?bytes(value):arguments.length===3?slice(value,offset,length):null;if(!data)unsupported('Signature.verify 重载');return call('signature.verify',[id,data]);},
          getProvider:function(){unsupported('Signature.getProvider');},setParameter:function(){unsupported('Signature.setParameter');},getParameters:function(){unsupported('Signature.getParameters');},getParameter:function(){unsupported('Signature.getParameter');},clone:function(){unsupported('Signature.clone');}};
        signatureIDs.set(object,id);signatureObjects.set(id,object);return javaObject(object,'Signature');
      }
      var Signature={getInstance:function(algorithm){if(arguments.length!==1)unsupported('Signature.getInstance Provider 重载');algorithm=NativeString(algorithm);return signatureObject(algorithm,call('createJavaSignature',[algorithm]));}};
      globalThis.__javaKeyObject=keyObject;globalThis.__javaSignatureObject=signatureObject;
      globalThis.__javaCharsetName=function(value){return charsets.get(value);};
      globalThis.__javaIsString=function(value){return typeof value==='string'||strings.has(value);};
      globalThis.__javaKeyMaterial=function(value,privateKey){var material=keys.get(value);if(!material)return undefined;if(material.privateKey!==privateKey)throw new Error('密钥类型不匹配');return __bytes(material.data.slice());};
      globalThis.__javaSignatureHandle=function(value){var id=signatureIDs.get(value);if(id===undefined)throw new Error('setSignature 需要 Java Signature 对象');return id;};
      function GCMParameterSpec(bits,value,offset,length){
        bits=integer(bits);if(bits<0)throw new Error('GCM tag 长度无效');
        var data=arguments.length===2?bytes(value).slice():slice(value,offset,length);
        var object={getIV:function(){return __bytes(data.slice());},getTLen:function(){return bits;}};params.set(object,{kind:'GCM',iv:data,tag:bits});return javaObject(object,'GCMParameterSpec');
      }
      function MGF1ParameterSpec(digest){
        if(arguments.length!==1)unsupported('MGF1ParameterSpec 构造函数重载');
        if(digest===null)throw new Error('MGF1 摘要不能为 null');digest=NativeString(digest);
        var object={getDigestAlgorithm:function(){return digest;}};mgfSpecs.set(object,digest);return javaObject(object,'MGF1ParameterSpec');
      }
      var mgfDefaults=Object.create(null);
      [['SHA1','SHA-1'],['SHA224','SHA-224'],['SHA256','SHA-256'],['SHA384','SHA-384'],['SHA512','SHA-512'],['SHA512_224','SHA-512/224'],['SHA512_256','SHA-512/256']].forEach(function(pair){var spec=MGF1ParameterSpec(pair[1]);MGF1ParameterSpec[pair[0]]=spec;mgfDefaults[pair[1]]=spec;});
      function PSpecified(value){
        if(arguments.length!==1)unsupported('PSource.PSpecified 构造函数重载');
        var data=bytes(value).slice();if(data.length>16384)unsupported('OAEP 标签超过 16 KiB');
        var object={getAlgorithm:function(){return 'PSpecified';},getValue:function(){return __bytes(data.slice());}};pSources.set(object,data);return javaObject(object,'PSpecified');
      }
      PSpecified.DEFAULT=PSpecified(__bytes([]));
      function OAEPParameterSpec(digest,mgf,mgfSpec,source){
        if(arguments.length!==4)unsupported('OAEPParameterSpec 构造函数重载');
        if(digest===null||mgf===null||source===null)throw new Error('OAEP 参数不能为 null');
        var label=pSources.get(source);if(!label)unsupported('OAEP PSource 类型');
        if(mgfSpec!==null&&!mgfSpecs.has(mgfSpec)&&!params.has(mgfSpec))unsupported('OAEP MGF AlgorithmParameterSpec 类型');
        digest=NativeString(digest);mgf=NativeString(mgf);
        var object={getDigestAlgorithm:function(){return digest;},getMGFAlgorithm:function(){return mgf;},getMGFParameters:function(){return mgfSpec;},getPSource:function(){return source;}};
        oaepSpecs.set(object,{mgf:mgfSpec,source:source});params.set(object,{kind:'OAEP',digest:digest,mgf:mgf,maskDigest:mgfSpecs.has(mgfSpec)?mgfSpecs.get(mgfSpec):null,label:label.slice()});return javaObject(object,'OAEPParameterSpec');
      }
      OAEPParameterSpec.DEFAULT=OAEPParameterSpec('SHA-1','MGF1',MGF1ParameterSpec.SHA1,PSpecified.DEFAULT);
      function parametersObject(algorithm,id,mgf){
        var object={getAlgorithm:function(){return algorithm;},init:function(value,format){
          var spec=params.get(value);
          if(spec){if(arguments.length!==1)throw new Error('AlgorithmParameters.init 参数类型无效');call('parameters.init',[id,spec]);if(spec.kind==='OAEP')parameterMGF.set(object,oaepSpecs.get(value).mgf);}
          else {if(arguments.length<1||arguments.length>2)unsupported('AlgorithmParameters.init 重载');if(format!=null&&typeof format!=='string'&&!strings.has(format))throw new Error('AlgorithmParameters 格式类型无效');call('parameters.decode',[id,bytes(value),format==null?null:NativeString(format)]);}
        },getEncoded:function(format){
          if(arguments.length>1)unsupported('AlgorithmParameters.getEncoded 重载');
          if(format!=null&&typeof format!=='string'&&!strings.has(format))throw new Error('AlgorithmParameters 格式类型无效');
          return __bytes(call('parameters.encoded',[id,format==null?null:NativeString(format)]));
        },getProvider:function(){unsupported('AlgorithmParameters.getProvider');},getClass:function(){unsupported('AlgorithmParameters.getClass');},toString:function(){unsupported('AlgorithmParameters.toString');}};
        algorithmParameters.set(object,id);classArgumentMethod(object,'AlgorithmParameters','getParameterSpec',1);if(mgf)parameterMGF.set(object,mgf);return javaObject(object,'AlgorithmParameters');
      }
      var AlgorithmParameters={getInstance:function(algorithm){
        if(arguments.length!==1)unsupported('AlgorithmParameters.getInstance Provider 重载');
        if(algorithm===null)throw new Error('AlgorithmParameters 算法不能为 null');
        algorithm=NativeString(algorithm);return parametersObject(algorithm,call('createParameters',[algorithm]));
      }};
      function cipherObject(transformation,id){
        if(cipherObjects.has(id))return cipherObjects.get(id);
        var cipherMGF;
        function input(args,optional){if(args.length===0&&optional)return __bytes([]);if(args.length===1)return bytes(args[0]);if(args.length===3)return slice(args[0],args[1],args[2]);unsupported('Cipher 输入／输出缓冲区重载');}
        function output(args,final){
          var data,target,offset;
          if(final&&args.length===2){data=__bytes([]);target=bytes(args[0]);offset=integer(args[1]);}
          else {data=slice(args[0],args[1],args[2]);target=bytes(args[3]);offset=args.length===4?0:integer(args[4]);}
          if(offset<0||offset>target.length)throw new Error('Cipher 输出范围无效');
          var result=call(final?'cipher.outputFinal':'cipher.outputUpdate',[id,data,target.length-offset]);
          for(var i=0;i<result.length;i++)target[offset+i]=result[i];return result.length;
        }
        var object={init:function(mode,key,parameter){
          if(arguments.length<2||arguments.length>3)unsupported('Cipher.init SecureRandom 重载');
          var material=keys.get(key),configuration=parameter==null?null:params.get(parameter);
          if(!material)throw new Error('Cipher 需要受支持的 Key 对象');
          if(parameter!=null&&!configuration){var parameterID=algorithmParameters.get(parameter);if(parameterID===undefined)unsupported('Cipher AlgorithmParameters／SecureRandom 对象');configuration=call('parameters.snapshot',[parameterID]);}
          call('cipher.init',[id,integer(mode),material.data,material.algorithm,configuration,typeof material.privateKey==='boolean'?material.privateKey:null]);
          cipherMGF=configuration&&configuration.kind==='OAEP'?(oaepSpecs.has(parameter)?oaepSpecs.get(parameter).mgf:parameterMGF.get(parameter)||mgfDefaults[configuration.maskDigest]):undefined;
        },getAlgorithm:function(){return transformation;},getBlockSize:function(){return call('cipher.getBlockSize',[id]);},
          getIV:function(){var v=call('cipher.getIV',[id]);return v===null?null:__bytes(v);},
          update:function(){if(arguments.length===4||arguments.length===5)return output(arguments,false);var v=call('cipher.update',[id,input(arguments,false)]);return v===null?null:__bytes(v);},
          updateAAD:function(){call('cipher.updateAAD',[id,input(arguments,false)]);},
          doFinal:function(){if(arguments.length===2||arguments.length===4||arguments.length===5)return output(arguments,true);return __bytes(call('cipher.doFinal',[id,input(arguments,true)]));},
          getParameters:function(){var value=call('cipher.getParameters',[id]);return value===null?null:parametersObject(value.algorithm,value.id,cipherMGF);},getProvider:function(){unsupported('Cipher.getProvider');},
          getOutputSize:function(length){return call('cipher.getOutputSize',[id,integer(length)]);},
          wrap:function(key){
            if(arguments.length!==1)unsupported('Cipher.wrap 重载');
            var material=keys.get(key);if(!material)throw new Error('Cipher.wrap 需要 Key');
            return __bytes(call('cipher.wrap',[id,material.data]));
          },unwrap:function(value,algorithm,type){
            if(arguments.length!==3)unsupported('Cipher.unwrap 重载');
            type=integer(type);if(type<1||type>3||algorithm===null)throw new Error('Cipher.unwrap 密钥类型或算法无效');
            algorithm=NativeString(algorithm);var data=__bytes(call('cipher.unwrap',[id,bytes(value)]));
            if(type===3)return SecretKeySpec(data,algorithm);
            var factory=KeyFactory.getInstance(algorithm);
            return type===1?factory.generatePublic(X509EncodedKeySpec(data)):factory.generatePrivate(PKCS8EncodedKeySpec(data));
          }};
        cipherObjects.set(id,object);return javaObject(object,'Cipher');
      }
      var Cipher={ENCRYPT_MODE:1,DECRYPT_MODE:2,WRAP_MODE:3,UNWRAP_MODE:4,PUBLIC_KEY:1,PRIVATE_KEY:2,SECRET_KEY:3,getInstance:function(transformation){
        if(arguments.length!==1)unsupported('Cipher.getInstance Provider 重载');
        transformation=NativeString(transformation);return cipherObject(transformation,call('createCipher',[transformation]));
      }};
      var CipherMode={},modeValues=[];
      ['encrypt','decrypt','wrap','unwrap'].forEach(function(name,index){
        var value={name:function(){return name;},ordinal:function(){return index;},getValue:function(){return index+1;},toString:function(){return name;}};
        cipherModes.set(value,index+1);CipherMode[name]=value;modeValues.push(value);
      });
      CipherMode.values=function(){return modeValues.slice();};
      CipherMode.valueOf=function(name){name=NativeString(name);if(!modeValues.some(function(v){return v.name()===name;}))throw new Error('CipherMode 名称无效');return CipherMode[name];};
      globalThis.__javaCipherObject=cipherObject;
      globalThis.__javaCipherMode=function(value){var mode=cipherModes.get(value);if(mode===undefined)throw new Error('setMode 需要 CipherMode');return mode;};
      globalThis.__javaSecretKeyObject=function(data,algorithm){return SecretKeySpec(__bytes(data),algorithm);};
      globalThis.__javaSecretKeyMaterial=function(value){
        if(value===null)return null;
        var material=keys.get(value);
        if(!material||material.privateKey!==undefined)throw new Error('init 需要 SecretKey');
        return {data:material.data.slice(),algorithm:material.algorithm};
      };
      globalThis.__javaParameterSpec=function(value){
        if(value===null)return null;
        var parameter=params.get(value);
        if(!parameter){if(typeof value!=='object'||algorithmParameters.has(value)||keys.has(value))throw new Error('AlgorithmParameterSpec 类型无效');unsupported('AlgorithmParameterSpec 类型');}
        if(parameter.kind==='OAEP')unsupported('Hutool 对称对象的 OAEP 参数');
        return {iv:parameter.iv.slice(),tag:parameter.tag};
      };
      function base64Data(value){return typeof value==='string'||strings.has(value)?utf8(value):bytes(value);}
      var AndroidBase64={DEFAULT:0,NO_PADDING:1,NO_WRAP:2,CRLF:4,URL_SAFE:8,NO_CLOSE:16,
        decode:function(value,a,b,c){var data=arguments.length===2?base64Data(value):slice(value,a,b),flags=arguments.length===2?a:c;
          return __bytes(call('base64.decode',[data,integer(flags)],true));},
        encode:function(value,a,b,c){var data=arguments.length===2?bytes(value):slice(value,a,b),flags=arguments.length===2?a:c;
          return __bytes(call('base64.encode',[data,integer(flags)],true));},
        encodeToString:function(){return text(AndroidBase64.encode.apply(null,arguments),'us-ascii');}};
      function javaBase64(encoding,url,mime){
        var result={};
        if(encoding){result.encode=function(value){return __bytes(call('java64.encode',[bytes(value),url,mime,false],true));};
          result.encodeToString=function(value){return text(result.encode(value),'us-ascii');};
          result.withoutPadding=function(){var next=javaBase64(true,url,mime);next.encode=function(value){return __bytes(call('java64.encode',[bytes(value),url,mime,true],true));};return next;};
        }else result.decode=function(value){return __bytes(call('java64.decode',[base64Data(value),url,mime],true));};
        result.wrap=function(){unsupported('Base64 InputStream／OutputStream');};return javaObject(result,encoding?'Base64.Encoder':'Base64.Decoder');
      }
      var JavaBase64={getEncoder:function(){return javaBase64(true,false,false);},getUrlEncoder:function(){return javaBase64(true,true,false);},
        getMimeEncoder:function(){if(arguments.length)unsupported('Base64 MIME 自定义换行');return javaBase64(true,false,true);},
        getDecoder:function(){return javaBase64(false,false,false);},getUrlDecoder:function(){return javaBase64(false,true,false);},getMimeDecoder:function(){return javaBase64(false,false,true);}};
      var Arrays={copyOf:function(value,length){value=bytes(value);length=integer(length);if(length<0)throw new Error('数组长度无效');if(length>1048576)unsupported('Arrays 超过 1 MiB');var out=value.slice(0,length);while(out.length<length)out.push(0);return __bytes(out);},
        copyOfRange:function(value,start,end){value=bytes(value);start=integer(start);end=integer(end);if(start<0||start>value.length||end<start)throw new Error('数组范围无效');return Arrays.copyOf(__bytes(value.slice(start,end)),end-start);},
        equals:function(a,b){return a===b||(a!==null&&b!==null&&a.length===b.length&&a.every(function(v,i){return (v&255)===(b[i]&255);}));},
        fill:function(value,a,b,c){value=bytes(value);var n=integer(arguments.length===2?a:c);if(n<-128||n>127)throw new Error('Java byte 参数越界');if(arguments.length===2){for(var i=0;i<value.length;i++)value[i]=n;}else if(arguments.length===4){a=integer(a);b=integer(b);if(a<0||b<a||b>value.length)throw new Error('数组范围无效');for(var i=a;i<b;i++)value[i]=n;}else unsupported('Arrays.fill 重载');},
        toString:function(value){if(value===null)throw new Error('Arrays.toString(null) 重载不明确');return '['+bytes(value).map(function(v){return (v<<24)>>24;}).join(', ')+']';}};
      var JavaUUID={randomUUID:function(){var text=JSON.parse(__utility('randomUUID','',''));
        return javaObject({toString:function(){return text;},valueOf:function(){return text;}},'UUID');}};
      var readerStaticOwners={'java.security.KeyFactory':'KeyFactory','javax.crypto.SecretKeyFactory':'SecretKeyFactory',
        'javax.crypto.Cipher':'Cipher','javax.crypto.Mac':'Mac','java.security.AlgorithmParameters':'AlgorithmParameters',
        'java.util.Base64':'','java.util.Arrays':'','java.util.UUID':'UUID',
        'android.util.Base64':'','java.nio.charset.StandardCharsets':''};
      function add(name,value){if(typeof value!=='function'){var methods=value,owner=readerStaticOwners[name];
        if(owner!==undefined){value=function(){
          if(!new.target&&arguments.length===1){var object=arguments[0];
            while(object!==null&&(typeof object==='object'||typeof object==='function')){
              if(owner&&javaOwnerGet(object)===owner)return object;object=javaPrototype(object);
            }
          }
          javaAccessError();
        };javaDefine(value,Symbol.hasInstance,{value:function(object){return !!owner&&javaOwnerGet(object)===owner;}});
        }else value=function(){throw new Error('Java 类没有可调用的公开构造函数：'+name);};
        Object.assign(value,methods);
      }classes[name]=value;javaObjectAdd(value);Object.defineProperty(value,'__javaClass',{value:name});}
      var nativeBytes=__bytes;__bytes=function(value){return javaObject(nativeBytes(value),'byte[]');};
      add('java.lang.String',JavaString);add('java.lang.Integer',JavaInteger);add('javax.crypto.Cipher',Cipher);add('javax.crypto.spec.SecretKeySpec',SecretKeySpec);
      add('cn.hutool.crypto.CipherMode',CipherMode);
      add('java.nio.charset.Charset',Charset);add('java.nio.charset.StandardCharsets',StandardCharsets);
      add('javax.crypto.spec.IvParameterSpec',IvParameterSpec);add('javax.crypto.spec.GCMParameterSpec',GCMParameterSpec);
      add('java.security.spec.MGF1ParameterSpec',MGF1ParameterSpec);add('javax.crypto.spec.OAEPParameterSpec',OAEPParameterSpec);
      add('javax.crypto.spec.PSource',{PSpecified:PSpecified});add('javax.crypto.spec.PSource.PSpecified',PSpecified);
      add('javax.crypto.spec.DESKeySpec',DESKeySpec);add('javax.crypto.spec.DESedeKeySpec',DESedeKeySpec);add('javax.crypto.SecretKeyFactory',SecretKeyFactory);
      add('java.security.MessageDigest',MessageDigest);add('javax.crypto.Mac',Mac);add('java.security.AlgorithmParameters',AlgorithmParameters);
      add('java.security.Signature',Signature);add('java.security.KeyFactory',KeyFactory);add('java.security.spec.PKCS8EncodedKeySpec',PKCS8EncodedKeySpec);add('java.security.spec.X509EncodedKeySpec',X509EncodedKeySpec);
      add('android.util.Base64',AndroidBase64);add('java.util.Base64',JavaBase64);add('java.util.Arrays',Arrays);
      add('java.util.UUID',JavaUUID);
      add('java.util.regex.Pattern',Pattern);add('java.util.regex.Matcher',Matcher);
      var parseDocument=typeof __document==='function'?__document:null;
      function Jsoup(){unsupported('org.jsoup.Jsoup 构造函数尚未实现');}
      Jsoup.parse=function(html,base){
        if(arguments.length<1||arguments.length>2||html===null)javaAccessError();
        if(!parseDocument){unsupported('Jsoup.parse HTML 解析宿主缺失');return null;}
        return parseDocument(NativeString(html),arguments.length===2&&base!==null?NativeString(base):'');
      };
      add('org.jsoup.Jsoup',Jsoup);
      ['java.util.regex.Pattern','java.util.regex.Matcher','org.jsoup.Jsoup'].forEach(function(name){classes[name]=new NativeProxy(classes[name],{get:function(target,key){
        if(key in target)return target[key];if(typeof key==='symbol'||key==='then'||key==='toJSON'||key==='__javaPackage'||key==='__html')return undefined;
        unsupported(name+'.'+key);
      },set:function(){unsupported(name+' 静态字段修改');}});});
      javaObjectAdd(classes['java.util.regex.Pattern']);javaObjectAdd(classes['java.util.regex.Matcher']);javaObjectAdd(classes['org.jsoup.Jsoup']);
      function namespace(name){if(packages[name])return packages[name];var target=Object.create(null);
        Object.defineProperty(target,'__javaPackage',{value:name});
        var prefix=name?name+'.':'';
        Object.keys(classes).forEach(function(full){if(full.indexOf(prefix)===0){var suffix=full.slice(prefix.length);if(suffix.indexOf('.')<0)target[suffix]=classes[full];}});
        return packages[name]=new NativeProxy(target,{get:function(object,key){
          if(typeof key!=='string'||key==='then'||key==='toJSON')return undefined;
          if(key in object)return object[key];
          var full=prefix+key;if(Object.keys(classes).some(function(c){return c.indexOf(full+'.')===0;}))return namespace(full);
          if(full==='java.io'||full==='java.security'||full==='java.security.spec'||full==='java.util.zip')return namespace(full);
          unsupported('Packages.'+full);
        }});
      }
      function JavaImporter(){if(!(this instanceof JavaImporter))return construct(JavaImporter,arguments);
        var target=this,imports=[];
        function lookup(name,strict){if(name in target)return target[name];var value;for(var i=0;i<imports.length;i++){var candidate=classes[imports[i]+'.'+name];if(candidate){if(value&&value!==candidate)javaImportError(name);value=candidate;}}if(value&&!strict)target[name]=value;return value;}
        this.importPackage=function(){for(var i=0;i<arguments.length;i++){var value=arguments[i];if(!value||typeof value.__javaPackage!=='string')throw new Error('JavaImporter.importPackage 需要包');if(imports.indexOf(value.__javaPackage)<0)imports.push(value.__javaPackage);}};
        this.importClass=function(){for(var i=0;i<arguments.length;i++){var value=arguments[i];if(!value||!value.__javaClass)throw new Error('JavaImporter.importClass 需要类');var name=value.__javaClass.split('.').pop(),current=lookup(name,true);if(current&&current!==value)javaImportError(name);target[name]=value;}};
        for(var i=0;i<arguments.length;i++){var value=arguments[i];if(value&&value.__javaPackage)this.importPackage(value);else this.importClass(value);}
        return new NativeProxy(target,{has:function(object,key){return typeof key==='string'&&lookup(key)!==undefined;},get:function(object,key){return typeof key==='string'?lookup(key):undefined;}});
      }
      globalThis.Packages=namespace('');globalThis.android=namespace('android');globalThis.javax=namespace('javax');globalThis.org=namespace('org');globalThis.JavaImporter=JavaImporter;
      function readerProxyArguments(args){
        if(args.length<2)return;
        for(var i=0;i<2;i++){
          var value=args[i],symbol=false;
          if(!symbol&&value!==null&&typeof value==='object'){try{readerProxySymbolValueOf(value);symbol=true;}catch(error){}}
          if(javaObjectHas(value)||symbol)throw new readerProxyTypeError('Proxy 不接受原阅读 Java 包装或 Symbol 对象作为 target 或 handler');
        }
      }
      var nativeRevocable=NativeProxy.revocable;
      function revocable(target,handler){readerProxyArguments(arguments);var record=readerApply(nativeRevocable,this,arguments);readerProxyAdd(record.proxy);return record;}
      globalThis.Proxy=new NativeProxy(NativeProxy,{construct:function(target,args,newTarget){readerProxyArguments(args);var object=construct(target,args,newTarget);readerProxyAdd(object);return object;}});
      javaDefine(globalThis.Proxy,'revocable',{value:revocable,writable:true,configurable:true});
      return javaObject;
    })();
    """#
}
