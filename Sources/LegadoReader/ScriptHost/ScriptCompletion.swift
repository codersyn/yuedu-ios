import Foundation
import JavaScriptCore
import CryptoKit

/// Bounded adapters for observed Rhino list completion and JavaImporter closures.
enum ScriptCompletion {
    private static let lock = NSLock()
    private static var parser: JSContext?
    private static var transform: JSValue?
    static func prepare(_ code: String, preserveListCompletion: Bool = true, run: (JSContext, () -> JSValue?) throws -> JSValue?) throws -> String {
        guard (preserveListCompletion && code.contains("if")) || (code.contains("JavaImporter") && code.contains("with")) else { return code }
        lock.lock(); defer { lock.unlock() }
        if parser == nil {
            let executable = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
            guard let url = Bundle.main.url(forResource: "acorn", withExtension: "js", subdirectory: "RuleParser")
                    ?? Optional(executable.appendingPathComponent("RuleParser/acorn.js")),
                  let data = try? Data(contentsOf: url), data.count <= 300000,
                  SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == "b95392d79457d0357555c5ed3e56302d074b92dff119bcf3b44179500b10e9df",
                  let text = String(data: data, encoding: .utf8), let context = JSContext(virtualMachine: JSVirtualMachine()) else {
                throw ScriptRuntime.ScriptError.unsupported("列表规则解析资源缺失或校验失败")
            }
            _ = try run(context) { context.evaluateScript(text) }
            guard context.exception == nil else { throw ScriptRuntime.ScriptError.unsupported("列表规则解析器初始化失败") }
            let function = try run(context) { context.evaluateScript(adapter) }
            guard context.exception == nil, let function else { throw ScriptRuntime.ScriptError.unsupported("列表语句结果适配器初始化失败") }
            parser = context; transform = function
        }
        let context = parser!, function = transform!
        context.exception = nil
        let name = "__yueduCompletion" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let result = try run(context) { function.call(withArguments: [code, name, preserveListCompletion]) }
        if let error = context.exception {
            let text = error.toString() ?? "规则语法错误"
            if text.contains("YUEDU_PARSE_LIMIT") { throw ScriptRuntime.ScriptError.tooLarge }
            throw ScriptRuntime.ScriptError.failed(String(text.prefix(300)))
        }
        guard let text = result?.toString(), text.utf8.count <= 512 * 1024 else { throw ScriptRuntime.ScriptError.tooLarge }
        return text
    }
    private static let adapter = #"""
    (function(){
      var Base=acorn.Parser,methods=Object.getOwnPropertyNames(Base.prototype);
      class Bounded extends Base {
        startNode(){if((this.nodes=(this.nodes||0)+1)>16384)throw Error('YUEDU_PARSE_LIMIT');return super.startNode();}
        startNodeAt(p,l){if((this.nodes=(this.nodes||0)+1)>16384)throw Error('YUEDU_PARSE_LIMIT');return super.startNodeAt(p,l);}
      }
      methods.forEach(function(name){if(name.indexOf('parse')!==0||typeof Base.prototype[name]!=='function')return;
        var fn=Base.prototype[name];Bounded.prototype[name]=function(){
          this.depth=(this.depth||0)+1;if(this.depth>512)throw Error('YUEDU_PARSE_LIMIT');
          try{return fn.apply(this,arguments);}finally{this.depth--;}
        };
      });
      return function(code,name,listCompletion){
        var tree=Bounded.parse(code,{ecmaVersion:'latest'}),last=tree.body[tree.body.length-1];
        var edits=[],imports=Object.create(null),scan=[tree],count=0;
        while(scan.length){
          var node=scan.pop();if(!node||typeof node!=='object')continue;
          if(node.type==='VariableDeclarator'&&node.id.type==='Identifier'&&node.init&&
             /^(NewExpression|CallExpression)$/.test(node.init.type)&&node.init.callee.type==='Identifier'&&node.init.callee.name==='JavaImporter')imports[node.id.name]=true;
          Object.keys(node).forEach(function(key){var value=node[key];if(Array.isArray(value))value.forEach(function(v){scan.push(v);});else if(value&&typeof value==='object')scan.push(value);});
        }
        scan=[tree];
        while(scan.length){
          var node=scan.pop();if(!node||typeof node!=='object')continue;
          if(node.type==='WithStatement'&&node.object.type==='Identifier'&&imports[node.object.name]&&node.body.type==='BlockStatement'){
            var names=[],holder=name+'With'+node.start;
            node.body.body.forEach(function(fn){if(fn.type!=='FunctionDeclaration'||!fn.id)return;
              if(++count>4096)throw Error('YUEDU_PARSE_LIMIT');
              var body=code.slice(fn.start,fn.id.start)+code.slice(fn.id.end,fn.end);
              edits.push([fn.end,';'+fn.id.name+'=('+body+');',0]);
              if(names.indexOf(fn.id.name)<0)names.push(fn.id.name);
            });
            if(names.length){
              // Modern block bindings and Annex B global copies can differ.
              // Export the final captured function after leaving the with block.
              edits.push([node.start,'{var '+holder+'={};',0]);
              edits.push([node.body.end-1,';'+names.map(function(n){return holder+'['+JSON.stringify(n)+']='+n+';';}).join(''),-1]);
              edits.push([node.end,';'+names.map(function(n){return n+'='+holder+'['+JSON.stringify(n)+'];';}).join('')+'}',0]);
            }
          }
          Object.keys(node).forEach(function(key){var value=node[key];if(Array.isArray(value))value.forEach(function(v){scan.push(v);});else if(value&&typeof value==='object')scan.push(value);});
        }
        var complete=listCompletion&&last&&last.type==='IfStatement'&&!last.alternate;
        var stack=complete?tree.body.slice():[],pos=0,initial='void 0';
        for(var i=0;i<tree.body.length&&tree.body[i].directive;i++){
          pos=tree.body[i].end;initial=code.slice(tree.body[i].expression.start,tree.body[i].expression.end);
        }
        while(stack.length){
          var n=stack.pop();if(!n||typeof n!=='object')continue;
          if(/^(FunctionDeclaration|FunctionExpression|ArrowFunctionExpression|ClassDeclaration|ClassExpression)$/.test(n.type))continue;
          if(n.type==='ExpressionStatement'&&!n.directive){
            if(++count>4096)throw Error('YUEDU_PARSE_LIMIT');
            edits.push([n.expression.start,'('+name+'=(',0],[n.expression.end,'))',1]);continue;
          }
          Object.keys(n).forEach(function(k){var v=n[k];if(Array.isArray(v)){for(var j=0;j<v.length;j++)stack.push(v[j]);}
            else if(v&&typeof v==='object')stack.push(v);});
        }
        if(complete)edits.push([pos,';let '+name+'=('+initial+');\n',2]);
        edits.sort(function(a,b){return b[0]-a[0]||a[2]-b[2];});
        for(var e=0;e<edits.length;e++)code=code.slice(0,edits[e][0])+edits[e][1]+code.slice(edits[e][0]);
        return complete?code+'\n;'+name+';':code;
      };
    })()
    """#
}
