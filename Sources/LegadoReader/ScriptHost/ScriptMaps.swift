import Foundation

/// Fixed reader Map access. Storage and method receivers use private identities.
enum ScriptMaps {
    static let javascript = #"""
    (function(){
      var NativeMap=Map,NativeProxy=Proxy,NativeString=String,NativeError=Error;
      var create=Object.create,define=Object.defineProperty,prototype=Object.getPrototypeOf,keys=Object.keys,isArray=Array.isArray;
      var apply=Reflect.apply,own=Function.prototype.call.bind(Object.prototype.hasOwnProperty);
      var mapGet=Function.prototype.call.bind(Map.prototype.get),mapSet=Function.prototype.call.bind(Map.prototype.set);
      var mapHas=Function.prototype.call.bind(Map.prototype.has),mapDelete=Function.prototype.call.bind(Map.prototype.delete);
      var mapClear=Function.prototype.call.bind(Map.prototype.clear),mapEach=Function.prototype.call.bind(Map.prototype.forEach);
      var mapSize=Function.prototype.call.bind(Object.getOwnPropertyDescriptor(Map.prototype,'size').get);
      var owners=new WeakMap(),ownerGet=Function.prototype.call.bind(WeakMap.prototype.get),ownerSet=Function.prototype.call.bind(WeakMap.prototype.set);
      var arrayPush=Function.prototype.call.bind(Array.prototype.push),arrayMap=Function.prototype.call.bind(Array.prototype.map);
      var arraySort=Function.prototype.call.bind(Array.prototype.sort),arrayJoin=Function.prototype.call.bind(Array.prototype.join),primitive=Symbol.toPrimitive;
      var nativeObjectText=Object.prototype.toString,methods=create(null),calls=0,units=0,entries=0,objects=0;
      var boundary=__unsupported,JavaString,isString,wrap,missing=create(null);
      var missingNames=['toString','equals','hashCode','entrySet','getOrDefault','forEach','replaceAll','putIfAbsent','replace','computeIfAbsent','computeIfPresent','compute','merge','wait','notify','notifyAll'];
      for(var n=0;n<missingNames.length;n++)missing[missingNames[n]]=true;
      function budget(){if(++calls>65536)boundary('Map 对象调用超过 65536 次');}
      function error(name){var e=new NativeError('Java Map 参数或接收者无效');define(e,'name',{value:name,writable:true,configurable:true});throw e;}
      function receiver(value,kind){while(value!==null&&(typeof value==='object'||typeof value==='function')){var state=ownerGet(owners,value);if(state){if(state.kind!==kind)error('InternalError');return state;}value=prototype(value);}error('InternalError');}
      function method(kind,name,arity,fn){var id=kind+'.'+name;if(methods[id])return methods[id];
        var f=function(){'use strict';budget();if(new.target||arguments.length!==arity)error('InternalError');return fn(receiver(this,kind),arguments);};
        define(f,'name',{value:name,configurable:true});return methods[id]=f;
      }
      function string(value){return isString(value)?NativeString(value):undefined;}
      function equal(a,b){if(a===b)return true;var x=string(a),y=string(b);return x!==undefined&&y!==undefined&&x===y;}
      function cost(value){return value===null||typeof value==='function'?0:NativeString(value).length;}
      function put(state,key,value){
        var k=key===null?null:string(key);if(k===undefined)boundary('Map 非 String／null 键尚未兼容');
        if(k===null&&state.kind==='linked-tree')error('JavaException');
        if(value!==null&&!isString(value)&&typeof value!=='function')boundary('Map 非 String／null／函数值尚未兼容');
        var present=mapHas(state.values,k),old=present?mapGet(state.values,k):null;
        var next=units+(present||k===null?0:k.length)+cost(value)-cost(old);
        if(next>4194304||(!present&&(entries>=16384||mapSize(state.values)>=16384)))boundary('Map 内容超过容量限制');
        if(!present&&state.kind==='hash'){
          var bucket=hash(k)&(state.capacity-1),count=0;
          mapEach(state.values,function(_,existing){if((hash(existing)&(state.capacity-1))===bucket)count++;});
          if(count>=8){if(state.capacity>=64)boundary('HashMap 树桶尚未兼容');state.capacity*=2;}
        }
        units=next;if(!present){entries++;state.version++;if(state.kind==='hash'&&mapSize(state.values)+1>state.capacity*0.75)state.capacity*=2;}
        mapSet(state.values,k,typeof value==='string'?JavaString(value):value);return old;
      }
      function lookup(state,key){var k=key===null?null:string(key);return k===undefined||!mapHas(state.values,k)?null:mapGet(state.values,k);}
      function hash(key){if(key===null)return 0;var h=0;for(var i=0;i<key.length;i++)h=(h*31+key.charCodeAt(i))|0;return (h^(h>>>16))>>>0;}
      function pairs(state){var out=[];mapEach(state.values,function(v,k){arrayPush(out,[k,v]);});
        if(state.kind==='hash')arraySort(out,function(a,b){return (hash(a[0])&(state.capacity-1))-(hash(b[0])&(state.capacity-1));});return out;}
      function remove(state,key){var k=key===null?null:string(key);if(k===undefined||!mapHas(state.values,k))return null;
        var old=mapGet(state.values,k);mapDelete(state.values,k);entries--;units-=(k===null?0:k.length)+cost(old);state.version++;return old;}
      function clear(state){mapEach(state.values,function(v,k){entries--;units-=(k===null?0:k.length)+cost(v);});if(mapSize(state.values))state.version++;mapClear(state.values);}
      function collection(map,index){
        if(++objects>4096)boundary('Map／集合对象超过 4096 个');
        var kind=map.kind+(index===0?'.keys':'.values'),state={kind:kind,map:map,index:index};
        var table={size:[0,function(s){return mapSize(s.map.values);}],isEmpty:[0,function(s){return mapSize(s.map.values)===0;}],
          contains:[1,function(s,a){var found=false;var list=pairs(s.map);for(var i=0;i<list.length;i++)if(equal(list[i][s.index],a[0]))found=true;return found;}],
          clear:[0,function(s){clear(s.map);}],toString:[0,function(s){return JavaString(collectionText(s));}],getClass:[0,function(){return null;}],
          iterator:[0,function(s){return iterator(s);} ]};
        var object=new NativeProxy(create(null),{get:function(_,key){if(key===primitive)return function(){return collectionText(state);};
          if(typeof key==='symbol'||key==='then'||key==='__html'||key==='toJSON')return undefined;
          if(own(table,key))return method(kind,key,table[key][0],table[key][1]);boundary('Map 集合.'+NativeString(key)+' 尚未兼容');}});
        ownerSet(owners,object,state);return wrap(object,kind,true);
      }
      function collectionText(state){var list=pairs(state.map),out=[];for(var i=0;i<list.length;i++)arrayPush(out,NativeString(list[i][state.index]));return '['+arrayJoin(out,', ')+']';}
      function iterator(view){
        if(++objects>4096)boundary('Map／集合对象超过 4096 个');
        var kind=view.kind+'.iterator',state={kind:kind,map:view.map,index:view.index,version:view.map.version,rows:pairs(view.map),cursor:0};
        var table={hasNext:[0,function(s){return s.cursor<s.rows.length;}],getClass:[0,function(){return null;}],
          next:[0,function(s){if(s.version!==s.map.version)error('JavaException');if(s.cursor>=s.rows.length)error('JavaException');var v=s.rows[s.cursor++][s.index];return typeof v==='string'?JavaString(v):v;} ]};
        var object=new NativeProxy(create(null),{get:function(_,key){if(typeof key==='symbol'||key==='then'||key==='__html'||key==='toJSON')return undefined;
          if(own(table,key))return method(kind,key,table[key][0],table[key][1]);boundary('Map 迭代器.'+NativeString(key)+' 尚未兼容');}});
        ownerSet(owners,object,state);return wrap(object,kind,true);
      }
      function map(data,kind){
        if(data===null)return null;if(++objects>4096)boundary('Map／集合对象超过 4096 个');kind=kind||'linked-tree';
        if(kind!=='linked-tree'&&kind!=='hash'&&kind!=='linked')boundary('Map 类尚未兼容');
        var state={kind:kind,values:new NativeMap(),version:0,capacity:16};
        var list=isArray(data)?data:arrayMap(keys(data),function(k){return [k,data[k]];});
        for(var i=0;i<list.length;i++){budget();put(state,list[i][0],list[i][1]);}
        var table={get:[1,function(s,a){return lookup(s,a[0]);}],put:[2,function(s,a){return put(s,a[0],a[1]);}],remove:[1,function(s,a){return remove(s,a[0]);}],
          containsKey:[1,function(s,a){var k=a[0]===null?null:string(a[0]);return k!==undefined&&mapHas(s.values,k);}],
          containsValue:[1,function(s,a){var found=false;mapEach(s.values,function(v){if(equal(v,a[0]))found=true;});return found;}],
          size:[0,function(s){return mapSize(s.values);}],isEmpty:[0,function(s){return mapSize(s.values)===0;}],clear:[0,clear],
          getClass:[0,function(){return null;}],keySet:[0,function(s){return collection(s,0);}],values:[0,function(s){return collection(s,1);}],
          putAll:[1,function(s,a){if(a[0]===null)error('JavaException');var other=ownerGet(owners,a[0]);var rows=other&&other.values?pairs(other):arrayMap(keys(a[0]),function(k){return [k,a[0][k]];});for(var i=0;i<rows.length;i++){budget();put(s,rows[i][0],rows[i][1]);}}]};
        var object=new NativeProxy(create(null),{
          get:function(_,key){if(typeof key==='string'&&mapHas(state.values,key)){budget();return mapGet(state.values,key);}
            if(typeof key==='symbol'||key==='then'||key==='__html'||key==='toJSON')return undefined;
            if(own(table,key))return method(kind,key,table[key][0],table[key][1]);if(own(missing,key))boundary('Map.'+key+' 尚未兼容');return undefined;},
          set:function(_,key,value){budget();if(typeof key!=='string')boundary('Map 非字符串属性写入尚未兼容');put(state,key,value);return true;},
          deleteProperty:function(){budget();return false;},has:function(_,key){return typeof key==='string'&&(mapHas(state.values,key)||own(table,key));},
          ownKeys:function(){budget();return arrayMap(pairs(state),function(p){if(p[0]===null)boundary('Map null 键 JSON 尚未兼容');return p[0];});},
          getOwnPropertyDescriptor:function(_,key){if(typeof key==='string'&&mapHas(state.values,key))return {value:mapGet(state.values,key),writable:true,enumerable:true,configurable:true};}
        });ownerSet(owners,object,state);return wrap(object,kind,true);
      }
      return function(wrapper){wrap=wrapper;JavaString=Packages.java.lang.String;isString=__javaIsString;
        define(Object.prototype,'toString',{value:function toString(){var state=ownerGet(owners,this);return state&&state.values?'[object JavaMap]':apply(nativeObjectText,this,[]);},writable:true,configurable:true});
        return map;
      };
    })()
    """#
}
