import Foundation

/// Map methods used by the original login/header hosts. The data object stays JSON-serializable.
enum ScriptMaps {
    static let javascript = #"""
    function __map(data){
      if(data===null)return null;
      var entries=Object.create(null),methods=Object.create(null);
      Object.keys(data).forEach(function(k){entries[k]=data[k];});
      data=entries;
      function method(name,fn){methods[name]=fn;}
      function has(key){return Object.prototype.hasOwnProperty.call(data,String(key));}
      function put(key,value){key=String(key);var old=has(key)?data[key]:null;data[key]=value;return old;}
      method('get',function(key){return has(key)?data[String(key)]:null;});
      method('put',put);
      method('remove',function(key){key=String(key);var old=has(key)?data[key]:null;delete data[key];return old;});
      method('containsKey',has);
      method('containsValue',function(value){return Object.keys(data).some(function(k){return data[k]===value;});});
      method('size',function(){return Object.keys(data).length;});
      method('isEmpty',function(){return Object.keys(data).length===0;});
      method('clear',function(){Object.keys(data).forEach(function(k){delete data[k];});});
      method('putAll',function(other){var value=other&&typeof other.toJSON==='function'?other.toJSON():other;Object.keys(value).forEach(function(k){put(k,value[k]);});});
      function collection(values){
        Object.defineProperty(values,'contains',{value:function(v){return values.indexOf(v)>=0;}});
        Object.defineProperty(values,'size',{value:function(){return values.length;}});
        Object.defineProperty(values,'toArray',{value:function(){return values.slice();}});
        Object.defineProperty(values,'iterator',{value:function(){var i=0;return{hasNext:function(){return i<values.length;},next:function(){if(i>=values.length)throw new Error('NoSuchElementException');return values[i++];}};}});
        return values;
      }
      method('keySet',function(){return collection(Object.keys(data));});
      method('values',function(){return collection(Object.keys(data).map(function(k){return data[k];}));});
      method('toJSON',function(){return data;});
      return new Proxy(Object.create(null),{
        get:function(_,key){return Object.prototype.hasOwnProperty.call(methods,key)?methods[key]:(has(key)?data[key]:undefined);},
        set:function(_,key,value){data[key]=value;return true;},
        deleteProperty:function(_,key){delete data[key];return true;},
        has:function(_,key){return has(key);},
        ownKeys:function(){return Object.keys(data);},
        getOwnPropertyDescriptor:function(_,key){return has(key)?{value:data[key],writable:true,enumerable:true,configurable:true}:undefined;}
      });
    }
    """#
}
